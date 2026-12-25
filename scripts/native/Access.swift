import AppKit
import ApplicationServices
import Security

// The frontmost process must also be signed by the expected vendor.
func verified(_ app: NSRunningApplication, target: Target) -> Bool {
    guard let id = app.bundleIdentifier, let path = app.bundleURL?.standardizedFileURL.path else { return false }
    let helper = target == .doubao && id == "com.bot.pc.doubao.browser" &&
        path == "/Applications/Doubao.app/Contents/Helpers/Doubao Browser.app"
    guard helper || Target.match(id, path) == target else { return false }
    var code: SecCode?
    let fields = [kSecGuestAttributePid as String: NSNumber(value: app.processIdentifier)] as CFDictionary
    let flags = SecCSFlags(rawValue: 0)
    let rule = "anchor apple generic and identifier \"\(id)\" and certificate leaf[subject.OU] = \"\(target.team)\""
    var requirement: SecRequirement?
    guard SecCodeCopyGuestWithAttributes(nil, fields, flags, &code) == errSecSuccess, let code,
          SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess,
          let requirement else { return false }
    return SecCodeCheckValidity(code, flags, requirement) == errSecSuccess
}

private func directChild(_ pid: pid_t, of parent: pid_t) -> Bool {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size && info.pbi_ppid == parent && info.pbi_uid == getuid()
}

struct Surface {
    var items: [Item] = []
    var actions: [Int: AXUIElement] = [:]
    let pid: pid_t
    var embeddedPID: pid_t?
    var rows = Set<Int>()

    func sameButton(_ key: Int, _ other: Surface, _ otherKey: Int) -> Bool {
        guard pid == other.pid, let a = actions[key], let b = other.actions[otherKey] else { return false }
        return CFEqual(a, b)
    }

    func press(_ key: Int) throws {
        guard let e = actions[key], isPressable(e), attr(e, "AXHidden") as? Bool != true,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            throw Stop("窗口或按钮已变化")
        }
        var owner: pid_t = 0
        guard AXUIElementGetPid(e, &owner) == .success else { throw Stop("按钮归属不明") }
        if owner != pid {
            guard owner == embeddedPID, directChild(owner,of:pid), let child = NSRunningApplication(processIdentifier:owner),
                  child.bundleIdentifier == "com.bot.pc.doubao.browser", verified(child,target:.doubao) else {
                throw Stop("按钮归属不明")
            }
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw Stop("已切换应用") }
        guard AXUIElementPerformAction(e, "AXPress" as CFString) == .success else { throw Stop("控件未响应") }
    }
}

private struct Candidate {
    let element: AXUIElement
    let trail: [Int]
    let inheritedButton: Int?
    let activity: Bool
}

final class Access {
    let target: Target
    let originalPID: pid_t
    var entered = false
    var trace = EntryTrace()
    var steps = [String]()
    private var trustedPIDs = Set<pid_t>()
    private var temporaryAX = [(AXUIElement,String)]()
    private var browser: NSRunningApplication?
    private var billingWindow: AXUIElement?

    init(_ target: Target, _ pid: pid_t) {
        self.target = target
        self.originalPID = pid
    }

    func front() throws -> NSRunningApplication {
        guard AXIsProcessTrusted() else { throw Stop("等待辅助功能授权") }
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated, !app.isHidden,
              app.processIdentifier == originalPID ||
              (entered && target == .doubao && app.bundleIdentifier == "com.bot.pc.doubao.browser" && directChild(app.processIdentifier,of:originalPID))
              else { throw Stop("已切换应用，停止本次操作") }
        if !trustedPIDs.contains(app.processIdentifier) {
            guard verified(app, target: target) else { throw Stop("应用签名或路径不匹配") }
            trustedPIDs.insert(app.processIdentifier)
        }
        return app
    }

    private func enableTree(_ element: AXUIElement, _ key: String) {
        if attr(element,key) as? Bool != true,
           AXUIElementSetAttributeValue(element,key as CFString,kCFBooleanTrue) == .success {
            temporaryAX.append((element,key))
        }
    }

    // Doubao hosts its web view in a separate, vendor-signed Chromium child.
    // Never probe browser processes belonging to other apps or other sessions.
    private func browserChild() -> NSRunningApplication? {
        guard target == .doubao else { return nil }
        var pids = [pid_t](repeating:0,count:64)
        let bytes = Int32(pids.count * MemoryLayout<pid_t>.stride)
        guard proc_listchildpids(originalPID, &pids, bytes) > 0 else { return nil }
        let found = pids.filter { $0 > 0 }.compactMap { NSRunningApplication(processIdentifier:$0) }.filter {
            $0.bundleIdentifier == "com.bot.pc.doubao.browser" && !$0.isTerminated &&
                verified($0, target:.doubao) && directChild($0.processIdentifier, of:originalPID)
        }
        return found.count == 1 ? found[0] : nil
    }

    func prepare() throws {
        let running = try front()
        let root = AXUIElementCreateApplication(running.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)
        if target == .workbuddy {
            enableTree(root, "AXManualAccessibility")
        } else {
            browser = browserChild()
            var roots = [root]
            if let browser {
                let chromium = AXUIElementCreateApplication(browser.processIdentifier)
                AXUIElementSetMessagingTimeout(chromium, 0.5)
                roots.append(chromium)
            }
            for elementRoot in roots {
                enableTree(elementRoot, "AXEnhancedUserInterface")
                enableTree(elementRoot, "AXManualAccessibility")
                if let win = element(attr(elementRoot,"AXFocusedWindow")) ?? element(attr(elementRoot,"AXMainWindow")) {
                    enableTree(win, "AXEnhancedUserInterface")
                }
            }
        }
        Thread.sleep(forTimeInterval: 0.35)
    }

    func finish() {
        for (owner, key) in temporaryAX.reversed() {
            AXUIElementSetAttributeValue(owner, key as CFString, kCFBooleanFalse)
        }
        temporaryAX.removeAll()
    }

    private func embeddedRoot(in window: AXUIElement, foreground: pid_t) -> AXUIElement? {
        guard foreground == originalPID, let browser, !browser.isTerminated,
              directChild(browser.processIdentifier, of:originalPID) else { return nil }
        let chromium = AXUIElementCreateApplication(browser.processIdentifier)
        AXUIElementSetMessagingTimeout(chromium,0.5)
        // Only a visible focused/main view embedded in this front window is eligible.
        let focused = element(attr(chromium,"AXFocusedWindow")) ?? element(attr(chromium,"AXMainWindow"))
        var roots = [AXUIElement]()
        if let focused { roots = [focused] }
        else if let windows = attr(chromium,"AXWindows") as? [AXUIElement] { roots = windows }
        if roots.isEmpty, let focus = element(attr(chromium,"AXFocusedUIElement")) {
            var node: AXUIElement? = focus
            for _ in 0..<36 {
                guard let candidate = node else { break }
                if attr(candidate,"AXRole") as? String == "AXWebArea" {
                    roots = [candidate]
                    break
                }
                node = element(attr(candidate, "AXParent"))
            }
        }
        trace.scopes["browser-roots"] = roots.count
        guard let host = frame(window) else { return nil }
        let matching = roots.filter {
            guard attr($0,"AXMinimized") as? Bool != true, attr($0,"AXHidden") as? Bool != true,
                  let rect = frame($0), rect.width > 120, rect.height > 120 else { return false }
            let overlap = host.intersection(rect)
            return !overlap.isNull && overlap.width * overlap.height >= rect.width * rect.height * 0.8
        }
        trace.scopes["aligned-views"] = matching.count
        return matching.count == 1 ? matching[0] : nil
    }

    func snapshot() throws -> Surface { try inspect(statement: false) }

    func prepareStatements() throws {
        let app = AXUIElementCreateApplication(try front().processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        if target == .workbuddy {
            enableTree(app, "AXEnhancedUserInterface")
            if let window = element(attr(app, "AXFocusedWindow")) {
                enableTree(window, "AXEnhancedUserInterface")
            }
        }
    }

    func reachedStatementStep(_ label: String) throws {
        guard target == .workbuddy, label != "账号菜单" else { return }
        let app = AXUIElementCreateApplication(try front().processIdentifier)
        guard let window = element(attr(app,"AXFocusedWindow")) ?? element(attr(app,"AXMainWindow")) else {
            throw Stop("窗口已变化")
        }
        enableTree(window, "AXEnhancedUserInterface")
        if ["套餐与积分","套餐和积分","订阅与用量","订阅和用量","查看积分余额","积分余额","积分管理"].contains(label) {
            billingWindow = window
        }
    }

    static func packagedBillingPage(_ address: String) -> Bool {
        guard let url = URL(string:address), url.isFileURL, url.host?.isEmpty != false,
              url.user == nil, url.password == nil, url.port == nil else { return false }
        return url.standardizedFileURL.path.hasPrefix(Target.workbuddy.path + "/Contents/Resources/")
    }

    func statementSnapshot() throws -> Surface {
        let page = try inspect(statement:true)
        // Only fixed navigation categories, never account, URL, balance or row text.
        let names = Set(page.items.compactMap { StatementNavigation.displayCategory($0.text) })
        trace.hints += names.sorted().map { name in
            let matches = page.items.filter { StatementNavigation.displayCategory($0.text) == name }
            let actions = Set(matches.compactMap(\.press)).filter { page.actions[$0] != nil }
            return name + " ×" + String(matches.count) + " / " + String(actions.count)
        }
        trace.scopes["rows"] = page.rows.count
        trace.scopes["account-match"] = Rules(app:target,items:page.items).hasAccount ? 1 : 0
        trace.scopes["source-fields"] = page.items.filter { $0.text.contains("签到") || $0.text.contains("Buddy加油站") }.count
        return page
    }

    private func inspect(statement: Bool) throws -> Surface {
        let running = try front()
        let app = AXUIElementCreateApplication(running.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        trace = EntryTrace()
        trace.navigation = steps
        var result = Surface(pid: running.processIdentifier)
        guard let window = element(attr(app, "AXFocusedWindow")) ?? element(attr(app, "AXMainWindow")),
              attr(window, "AXMinimized") as? Bool != true else { throw Stop("等待应用窗口") }
        var todo = [Candidate(element: window, trail: [], inheritedButton: nil, activity: false)]
        if let browser, !browser.isTerminated {
            trace.scopes["verified-browser"] = 1
            if let view = embeddedRoot(in:window,foreground:running.processIdentifier) {
                result.embeddedPID = browser.processIdentifier
                todo.append(Candidate(element:view,trail:[],inheritedButton:nil,activity:false))
            } else if directChild(browser.processIdentifier, of:running.processIdentifier) {
                // A remote subtree may already be present under the host window.
                result.embeddedPID = browser.processIdentifier
            }
        }
        if let focus = element(attr(app, "AXFocusedUIElement")),
           let role = attr(focus, "AXRole") as? String, ["AXMenu","AXMenuItem"].contains(role) {
            let menu = role == "AXMenu" ? focus : element(attr(focus, "AXParent"))
            if let menu, attr(menu,"AXRole") as? String == "AXMenu" {
                todo.append(Candidate(element: menu, trail: [], inheritedButton: nil, activity: false))
            }
        }
        if statement && target == .workbuddy,
           let focus = element(attr(app, "AXFocusedUIElement")),
           let host = element(attr(focus, "AXWindow")), CFEqual(host, window) {
            var ancestor: AXUIElement? = focus
            var outerWeb: AXUIElement?
            for _ in 0..<42 {
                guard let node = ancestor else { break }
                if CFEqual(node, window) {
                    if let outerWeb {
                        todo.append(Candidate(element: outerWeb, trail: [], inheritedButton: nil, activity: false))
                    }
                    break
                }
                if attr(node,"AXRole") as? String == "AXWebArea" { outerWeb = node }
                ancestor = element(attr(node, "AXParent"))
            }
        }
        let hostFrame = frame(window)
        let isBillingWindow = statement && target == .workbuddy && (billingWindow.map { CFEqual(window,$0) } ?? false)
        let limit = ProcessInfo.processInfo.systemUptime + 5
        let names = ["AXRole", "AXTitle", "AXDescription", "AXIdentifier", "AXHidden",
                     "AXEnabled", "AXChildren", "AXDOMIdentifier", "AXHelp", "AXDOMClassList"] as CFArray
        var seen = Set<AXUIElement>()
        var cursor = 0
        var shellRoots = Set<Int>()
        var signedShells = Set<Int>()
        var sidebars = Set<Int>()
        var cards = Set<Int>()
        var notices = Set<Int>()
        var profileRoots = Set<Int>()
        var menuRoots = Set<Int>()
        var webRoots = Set<Int>()
        var stationRoots = Set<Int>()
        var statementPanels = Set<Int>()
        var popups = Set<Int>()
        var excludedActions = Set<Int>()
        let namedSettingsWindow = statement &&
            ["设置","偏好设置","豆包设置","WorkBuddy设置","Settings","Preferences"].contains(
                (attr(window,"AXTitle") as? String ?? "").filter { !$0.isWhitespace })
        while cursor < todo.count {
            if cursor >= 2200 || ProcessInfo.processInfo.systemUptime > limit { throw Stop("界面过于复杂，未提交") }
            let c = todo[cursor]
            let k = cursor
            cursor += 1
            let e = c.element
            if !seen.insert(e).inserted { continue }
            var owner: pid_t = 0
            guard AXUIElementGetPid(e,&owner) == .success, owner == result.pid || owner == result.embeddedPID else { continue }
            var list: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(e, names, AXCopyMultipleAttributeOptions(rawValue: 0), &list) == .success,
                  let a = list as? [Any], a.count == 10, let role = a[0] as? String else { trace.unreadable += 1; continue }
            guard a[4] as? Bool != true else { continue }
            trace.mark(role)
            if ["AXTextField","AXTextArea","AXSecureTextField","AXSearchField","AXComboBox","AXMenuBar","AXDockItem"].contains(role) { continue }
            if role == "AXArticle" && (!statement || statementPanels.isDisjoint(with:c.trail)) { continue }
            var activity = c.activity
            if role == "AXWebArea" {
                let raw = attr(e,"AXURL")
                let fallback = c.trail.isEmpty || webRoots.isDisjoint(with: c.trail) ? (attr(window,"AXDocument") as? String ?? "") : ""
                let url = (raw as? URL)?.absoluteString ?? raw as? String ?? attr(e,"AXDocument") as? String ?? fallback
                let kind = EntryTrace.webKind(url)
                trace.web[kind,default:0] += 1
                if target == .doubao {
                    activity = Rules.activityURL(url)
                    if statement && activity { continue }
                    if statement && (kind == "doubao-other" ||
                        (result.embeddedPID != nil && Self.isInternalSettings(url))) {
                        statementPanels.insert(k)
                    } else if !activity {
                        guard kind == "doubao-shell" || (kind == "doubao-internal-shell" && result.embeddedPID != nil) else { continue }
                        shellRoots.insert(k)
                        if kind == "doubao-internal-shell" { signedShells.insert(k) }
                    }
                } else if !["local","buddy-site","no-url"].contains(kind) { continue }
                if statement && target == .workbuddy {
                    if kind == "buddy-site" { statementPanels.insert(k) }
                    if isBillingWindow && kind == "local" && webRoots.isDisjoint(with:c.trail),
                       Self.packagedBillingPage(url), let rect = frame(e), let hostFrame,
                       hostFrame.contains(CGPoint(x:rect.midX,y:rect.midY)) {
                        // Only the local top-level UI in the verified billing
                        // window reached by pressing the vendor's own plan tab.
                        statementPanels.insert(k)
                        trace.scopes["packaged-billing",default:0] += 1
                    }
                    if kind != "buddy-site" && !webRoots.isDisjoint(with: c.trail) { continue }
                }
                webRoots.insert(k)
            }
            let ids = ([a[7] as? String ?? "",a[3] as? String ?? ""] +
                       (a[9] as? [String] ?? [])).map { $0.lowercased() }
            // A display name is not an identifier. Match exact, known DOM classes
            // as well as AX identifiers, and never use a generic avatar image.
            let recognized = ids.first { Rules.profileIDs.contains($0) || Rules.stationIDs.contains($0) }
            let statementID = statement ? ids.first(where: StatementNavigation.identifiers.contains) : nil
            let identifier = recognized ?? statementID ?? ""
            if ids.contains(where: { ["chat-message","chat-messages","message-content","message-list","conversation-content",
                                       "markdown-body","editor-content","chat-history","chat-content","thread-messages",
                                       "message-list-container","monaco-editor","chat-input"].contains($0) }) { continue }
            if statement {
                if role == "AXRow" { result.rows.insert(k) }
                if (role == "AXWebArea" && namedSettingsWindow) || ["AXSheet","AXDialog","AXPopover"].contains(role) ||
                    (role == "AXGroup" && ["AXDialog","AXApplicationDialog"].contains(attr(e, "AXSubrole") as? String ?? "")) ||
                    ids.contains(where: { id in
                        ["settings","setting-panel","settingmodal","setting-modal","setting-content","settingcontainer",
                         "setting-wrapper","subscription-usage","billing-","billing_","credits-","credit-detail",
                         "credit-record","quota-","quota_","plan-credits","subscription-","benefit-detail",
                         "reward-detail","incentive-detail","gift-detail"].contains(where: id.contains)
                    }) { statementPanels.insert(k) }
                if ["AXMenu","AXMenuItem","AXPopover"].contains(role) ||
                    ids.contains(where: { id in
                        ["user-menu-popover","user-menu-items","account-menu","user-popover","profile-menu",
                         "menu-popup","user-menu-item","user-dropdown","account-popover"].contains(where: id.contains)
                    }) { popups.insert(k) }
            }
            if Rules.profileIDs.contains(identifier) { profileRoots.insert(k) }
            if target == .doubao && !activity && EntryTrace.sidebar(ids) { menuRoots.insert(k) }
            if Rules.stationIDs.contains(identifier) { stationRoots.insert(k) }
            if target == .doubao && !activity && ["AXGroup","AXList"].contains(role) &&
                ["AXLandmarkNavigation","AXLandmarkComplementary"].contains(attr(e,"AXSubrole") as? String ?? "") {
                menuRoots.insert(k)
            }
            if ["AXMenu","AXMenuItem","AXMenuButton","AXPopUpButton"].contains(role)
                || ids.contains(where:{ ["user-menu","user-menu-popover","user-menu-items","sidebar","account-panel",
                                           "user-menu-trigger-edition-row","user-menu-header","user-menu-section",
                                           "sidebar-bottom","sidebar-footer","user-menu-item","user-menu-trigger-name"].contains($0) }) {
                menuRoots.insert(k)
            }
            let inShell = !shellRoots.isDisjoint(with: c.trail) && !activity
            // Do not propagate permissions into nested pages, even a chat
            // webview contained inside the official Chromium window.
            let insideNative = target == .doubao && inShell &&
                (c.trail.first(where: webRoots.contains).map(signedShells.contains) ?? false)
            if insideNative {
                if ids.contains(where:{ $0.contains("sidebar") || $0.contains("side-bar") }) { sidebars.insert(k) }
                if role == "AXGroup", !sidebars.isDisjoint(with:c.trail),
                   ids.contains(where:{ $0.contains("checkin") || $0.contains("check-in") }),
                   cards.isDisjoint(with:c.trail) {
                    cards.insert(k)
                    trace.scopes["daily-card",default:0] += 1
                }
                if ["AXAlert","AXStatus"].contains(role) || ids.contains(where:{
                    $0.contains("toast") || $0.contains("checkin-success") || $0.contains("check-in-success")
                }) { notices.insert(k) }
            }
            let card = insideNative ? c.trail.first(where:cards.contains) : nil
            if target == .workbuddy && !statement &&
                (["AXAlert","AXStatus"].contains(role) || ids.contains(where:{
                    ["toast","toast-content","ant-message-success","wb-toast","wb-toast-success","message-success"].contains($0)
                })) { notices.insert(k) }
            let notice = (insideNative || target == .workbuddy) &&
                (notices.contains(k) || !notices.isDisjoint(with:c.trail))
            let inMenu = menuRoots.contains(k) || !menuRoots.isDisjoint(with: c.trail)
            let inProfile = profileRoots.contains(k) || !profileRoots.isDisjoint(with: c.trail)
            let inStation = stationRoots.contains(k) || !stationRoots.isDisjoint(with: c.trail)
            let inWeb = !webRoots.isDisjoint(with: c.trail)
            var fields = [a[1] as? String ?? "", a[2] as? String ?? "", a[8] as? String ?? ""]
            if ["AXStaticText","AXHeading","AXMenuItem"].contains(role) && fields[0].isEmpty ||
                (statement && ["AXButton","AXLink","AXCell","AXRow","AXStaticText","AXGroup","AXTab"].contains(role)) {
                fields.append(attr(e,"AXValue") as? String ?? "")
            }
            let labels = Set(fields.filter { !$0.isEmpty && $0.count <= 96 }.map { $0.filter { !$0.isWhitespace } })
            let control = ["AXButton","AXMenuItem","AXMenuButton","AXPopUpButton","AXLink","AXCheckBox","AXRadioButton"].contains(role)
            var button: Int? = c.inheritedButton
            if let inherited = button, !c.trail.prefix(3).contains(inherited) { button = nil }
            let enabled = a[5] as? Bool != false
            if control || role == "AXWebArea" || !enabled { button = nil }
            // An unlabelled wrapper often owns AXPress. Keep its identity for
            // nearby child labels, never a page-wide or arbitrary outer action.
            let groupCandidate = role == "AXGroup" && (statement || button == nil || inMenu || inProfile || activity)
            if enabled && (control || groupCandidate || (button == nil && ["AXImage","AXStaticText"].contains(role)
                && (!labels.isEmpty || recognized != nil))) && isPressable(e) {
                button = k
                result.actions[k] = e
            }
            if statement, let button {
                // Reject a nearby child caption inherited from an unrelated action.
                if labels.contains(where:{ text in
                    ["立即领取","签到领取","领取积分","立即签到","领取奖励","确认支付","开通","购买",
                     "订阅套餐","充值","续费","兑换","升级套餐","邀请好友","切换账号","退出登录"].contains(where:text.contains)
                }) || ["AXCheckBox","AXSwitch","AXTextField"].contains(role) {
                    excludedActions.insert(button)
                }
                if role == "AXLink", let raw = attr(e,"AXURL") {
                    let address = (raw as? URL)?.absoluteString ?? (raw as? String ?? "")
                    let kind = EntryTrace.webKind(address)
                    if !(target == .doubao ? kind == "doubao-other" : kind == "buddy-site") {
                        excludedActions.insert(button)
                    }
                }
            }
            if !statement { trace.inspect(k,role,fields,ids,c.trail,k == button,c.inheritedButton) }
            if let recognized { trace.scopes[recognized,default:0] += 1 }
            let checked = role == "AXCheckBox" && (attr(e,"AXValue") as? NSNumber)?.boolValue == true
            let candidates = labels.isEmpty && (recognized != nil || statementID != nil || checked) ? Set([""]) : labels
            for label in candidates {
                if statement {
                    guard card == nil, !notice, !activity, !inStation || identifier == "user-menu-enterprise-badge" else { continue }
                    let popup = popups.contains(k) || !popups.isDisjoint(with: c.trail)
                    let panel = statementPanels.contains(k) || !statementPanels.isDisjoint(with: c.trail)
                    let blocker = label.contains("验证") || label.contains("登录") || label.contains("账号异常") ||
                        label.contains("选择账号") || label.contains("请先同意") || ["企业版","企业空间","团队版","企业账号"].contains(label) ||
                        identifier == "user-menu-enterprise-badge"
                    let account = target == .doubao && Rules.account.contains(label)
                    let profile = account || Rules.profileIDs.contains(identifier)
                    let token = label.first.map { $0.isNumber || "+＋-−".contains($0) } ?? false
                    let rowField = token || ["今天","今日","昨天","昨日","已到账","到账","入账","已发放",
                        "余额","过期","消耗","失效","支出","时间","日期","变动","类型","来源","暂无记录"].contains(label)
                    let trustedScope = panel || popup || !inWeb
                    if !trustedScope && !profile && !blocker && statementID == nil { continue }
                    if trustedScope {
                        for term in ["额度","积分","用量","明细","详情","记录","赠送","发放","签到","到期",
                                     "充值","套餐","加载中","加载失败","网络错误","重试","登录","奖励","有效期"] where label.contains(term) {
                            trace.scopes["term-" + term,default:0] += 1
                        }
                    }
                    let rowMarker = trustedScope && (StatementParser.isDisqualifier(label) ||
                        ["已获得","获得","已入账","领取成功","Buddy加油站","每日领取","签到","今日签到",
                         "签到赠送","明细类型","积分收入","额度流水","额度变动明细","发放时间","获得时间","获取时间",
                         "变动时间"].contains(where:label.contains))
                    if trustedScope, trace.hints.count < 24, ["明细","赠送","奖励积分"].contains(where:label.contains) {
                        // Fixed vocabulary only, no original labels or numbers.
                        let concepts = ["查看","明细","记录","详情","活动","赠送","额度","积分","发放","奖励",
                            "领取","获取","使用","消耗","可用","剩余","已用","总计","到期","套餐","订阅"].filter(label.contains)
                        let kind = ["AXButton","AXStaticText","AXLink","AXGroup","AXMenuItem","AXTab"].contains(role) ? role : "other"
                        let key = button.map { String($0) } ?? "none"
                        trace.hints.append(kind + " " + concepts.joined(separator:"/") + " action=" + key)
                    }
                    guard profile || blocker || statementID != nil || rowMarker || rowField ||
                        StatementNavigation.relevant(label) else { continue }
                    let rect = frame(e)
                    var scopedID = identifier
                    if account {
                        guard let button, let action = result.actions[button], let area = frame(action), let hostFrame,
                              area.width <= hostFrame.width * 0.45, area.height <= hostFrame.height * 0.20,
                              hostFrame.contains(CGPoint(x:area.midX,y:area.midY)),
                              area.midX < hostFrame.minX + hostFrame.width * 0.38,
                              area.midY > hostFrame.minY + hostFrame.height * 0.68 else { continue }
                        scopedID = "statement-profile"
                    }
                    if popup && ["设置","系统设置","偏好设置"].contains(label) { scopedID = "statement-menu" }
                    // For an embedded document, never use the chat or an unscoped
                    // control as a destination, statement heading or receipt row.
                    if !blocker, let rect, let hostFrame, !hostFrame.intersects(rect) { continue }
                    let allowedRole = ["AXButton","AXMenuItem","AXMenuButton","AXPopUpButton","AXLink",
                                       "AXStaticText","AXGroup","AXTab","AXRadioButton","AXImage"].contains(role)
                    var action = allowedRole && !blocker && rect != nil ? button : nil
                    if action == nil, !blocker, allowedRole, panel, let rect, let hostFrame,
                       StatementNavigation.detailCaption(app:target,text:label) {
                        // A text node may sit under several layout wrappers. Only
                        // accept a unique, small labelled action enclosing it.
                        let owners = c.trail.prefix(5).filter { id in
                            guard let candidate = result.actions[id], let area = frame(candidate),
                                  let role = attr(candidate,"AXRole") as? String,
                                  ["AXButton","AXGroup","AXLink"].contains(role),
                                  area.width <= min(420,hostFrame.width * 0.6), area.height <= 60,
                                  area.contains(CGPoint(x:rect.midX,y:rect.midY)) else { return false }
                            return true
                        }
                        if owners.count == 1 { action = owners.first }
                    }
                    result.items.append(Item(k,label,role:role,identifier:scopedID,trail:c.trail,press:action,bounds:rect))
                    continue
                }
                if inShell && card == nil && !notice {
                    let profile = Rules.account.contains(label) || Rules.profiles.contains(label) || inProfile
                    let menuButton = Rules.menus.contains(label) && ["AXButton","AXMenuItem"].contains(role)
                    let blocker = label.contains("验证") || label.contains("登录") || label.contains("请先同意")
                    var sidebarAccount = false
                    if profile, let button, let action = result.actions[button], let rect = frame(action), let hostFrame,
                       rect.width <= hostFrame.width * 0.45, rect.height <= hostFrame.height * 0.20,
                       hostFrame.contains(CGPoint(x:rect.midX,y:rect.midY)), rect.midX < hostFrame.minX + hostFrame.width * 0.38,
                       rect.midY > hostFrame.minY + hostFrame.height * 0.68 {
                        // A bounded, labelled accessibility action in the account
                        // bar. No pointer events or coordinate clicks are used.
                        sidebarAccount = true
                    }
                    if !(inMenu || inProfile || sidebarAccount || menuButton || blocker ||
                        (profile && ["AXButton","AXPopUpButton","AXMenuButton"].contains(role))) { continue }
                    if !(profile || Rules.menus.contains(label) || blocker) { continue }
                }
                if target == .workbuddy && inWeb && !inMenu && !inProfile && !inStation {
                    // Outside the account menu and reward widgets only known
                    // navigation controls and blocking prompts are relevant.
                    let nav = (Rules.profiles.contains(label) || Rules.buddyEntries.contains(label)) && control
                    let success = notice && Rules.buddySuccess(label) != nil
                    if !nav && !success && !label.contains("验证") && !label.contains("登录") &&
                        !["企业版","团队版","企业空间","活动已结束"].contains(label) { continue }
                }
                let row = ["签到","可领","领取","已领","已完成","✓","✔"].contains(where: label.contains) || checked
                result.items.append(Item(k, label, role: role, identifier: identifier, trail: c.trail, press: button,
                                      activity: activity, checked: checked, bounds: row ? frame(e) : nil, card:card, notice:notice))
            }
            var children = a[6] as? [AXUIElement] ?? []
            if children.isEmpty && (target == .doubao || statement) && ["AXGroup","AXWindow","AXScrollArea","AXWebArea"].contains(role) {
                children = attr(e,"AXVisibleChildren") as? [AXUIElement] ?? []
            }
            if isBillingWindow && ["AXSplitGroup","AXScrollArea","AXWebArea","AXWindow","AXGroup","AXTabGroup"].contains(role) {
                // Electron can expose the detail pane via navigation-order or
                // contents attributes even when AXChildren lists only the tabs.
                for key in ["AXContents","AXChildrenInNavigationOrder","AXVisibleChildren"] {
                    guard let more = attr(e,key) as? [AXUIElement] else { continue }
                    let additions = more.filter { node in
                        guard !seen.contains(node), !children.contains(node),
                              let owner = element(attr(node,"AXWindow")), CFEqual(owner,window),
                              let parent = element(attr(node,"AXParent")), CFEqual(parent,e) else { return false }
                        return true
                    }
                    if !additions.isEmpty {
                        trace.scopes["extra-content",default:0] += additions.count
                        children += additions
                    }
                }
            }
            if statement && children.isEmpty && ["AXTable","AXOutline","AXGrid","AXList","AXSplitGroup"].contains(role) {
                children = attr(e,"AXVisibleRows") as? [AXUIElement] ??
                    attr(e,"AXRows") as? [AXUIElement] ?? attr(e,"AXVisibleChildren") as? [AXUIElement] ?? []
            }
            if !children.isEmpty && c.trail.count < 42 {
                if todo.count + children.count > 3000 { throw Stop("控件过多，未提交") }
                let path = [k] + c.trail
                for child in children {
                    todo.append(Candidate(element: child, trail: path, inheritedButton: button,
                                          activity: activity))
                }
            }
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == result.pid else { throw Stop("已切换应用") }
        if statement {
            trace.scopes["statement-panels"] = statementPanels.count
            trace.scopes["popups"] = popups.count
            for key in excludedActions { result.actions.removeValue(forKey:key) }
            guard let current = element(attr(app,"AXFocusedWindow")) ?? element(attr(app,"AXMainWindow")),
                  CFEqual(current,window) else { throw Stop("窗口已变化") }
        }
        return result
    }
}

extension Access {
    private static func isInternalSettings(_ raw: String) -> Bool {
        guard let url = URL(string: raw), url.scheme == "chrome", url.port == nil,
              url.user == nil, url.password == nil, let host = url.host else { return false }
        return ["doubao-settings","doubaowork-settings","doubao-setting"].contains(host.lowercased())
    }

    // Menu bar lookup is limited to the vendor's own application menu.
    // Never send a shortcut to the frontmost window or open System Settings.
    func openStatementSettings(valid: () -> Bool) throws -> Bool {
        func lookup() throws -> AXUIElement? {
            let current = try front()
            guard current.processIdentifier == originalPID, verified(current, target: target),
                  let bar = element(attr(AXUIElementCreateApplication(originalPID), "AXMenuBar")),
                  let entries = attr(bar, "AXChildren") as? [AXUIElement] else { return nil }
            let titles = target == .doubao ? ["豆包","Doubao","豆包工作"] : ["WorkBuddy","腾讯WorkBuddy"]
            func title(_ item: AXUIElement) -> String {
                (attr(item, "AXTitle") as? String ?? "").filter { !$0.isWhitespace }
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".…"))
            }
            let own = entries.filter { titles.contains(title($0)) && attr($0,"AXRole") as? String == "AXMenuBarItem" }
            guard own.count == 1, let child = attr(own[0],"AXChildren") as? [AXUIElement],
                  child.count == 1, attr(child[0],"AXRole") as? String == "AXMenu",
                  let actions = attr(child[0],"AXChildren") as? [AXUIElement] else { return nil }
            let matches = actions.filter { item in
                var owner: pid_t = 0
                let name = title(item)
                guard ["设置","偏好设置","豆包设置","WorkBuddy设置","Preferences","Settings"].contains(name)
                       || (name == "系统设置" && attr(item,"AXMenuItemCmdChar") as? String == ",") else { return false }
                return AXUIElementGetPid(item,&owner) == .success && owner == originalPID &&
                    attr(item,"AXRole") as? String == "AXMenuItem" && attr(item,"AXHidden") as? Bool != true &&
                    isPressable(item)
            }
            return matches.count == 1 ? matches[0] : nil
        }
        guard valid(), let first = try lookup() else { return false }
        guard let second = try lookup(), CFEqual(first, second), valid(),
              try front().processIdentifier == originalPID else { throw Stop("应用菜单已变化") }
        guard AXUIElementPerformAction(second,"AXPress" as CFString) == .success else { throw Stop("应用设置未响应") }
        return true
    }
}
