import Foundation
import CoreGraphics

enum Target: String, CaseIterable {
    case doubao, workbuddy
    var name: String { self == .doubao ? "豆包" : "WorkBuddy" }
    var unit: String { self == .doubao ? "额度" : "积分" }
    var mainID: String { self == .doubao ? "com.bot.pc.doubao" : "com.tencent.workbuddy.mac" }
    var path: String { self == .doubao ? "/Applications/Doubao.app" : "/Applications/WorkBuddy.app" }
    var team: String { self == .doubao ? "96L78H6LMH" : "FN2V63AD2J" }
    static func match(_ identifier: String?, _ path: String?) -> Target? {
        allCases.first { $0.mainID == identifier && $0.path == path }
    }
}

struct Item {
    let key: Int
    let role: String
    let text: String
    let identifier: String
    let trail: [Int]
    let press: Int?
    let activity: Bool
    let checked: Bool
    let bounds: CGRect?
    let card: Int?
    let notice: Bool

    init(_ key: Int, _ text: String, role: String = "AXStaticText", identifier: String = "",
         trail: [Int] = [], press: Int? = nil, activity: Bool = false, checked: Bool = false,
         bounds: CGRect? = nil, card: Int? = nil, notice: Bool = false, keepSpaces: Bool = false) {
        self.key = key
        self.role = role
        self.text = keepSpaces ? text.split(whereSeparator: \.isWhitespace).joined(separator:" ") : text.filter { !$0.isWhitespace }
        self.identifier = identifier.lowercased()
        self.trail = trail
        self.press = press
        self.activity = activity
        self.checked = checked
        self.bounds = bounds
        self.card = card
        self.notice = notice
    }

    func near(_ other: Item, _ depth: Int) -> Bool {
        if key == other.key { return true }
        // Trails start at the parent. Never join controls across unrelated panels.
        let a = Set(([key] + trail).prefix(depth + 1))
        return !a.isDisjoint(with: ([other.key] + other.trail).prefix(depth + 1))
    }

    func sameRow(_ other: Item) -> Bool {
        if key == other.key { return true }
        guard near(other, 3) else { return false }
        if let a = bounds, let b = other.bounds, a.height > 0, b.height > 0 {
            return abs(a.midY - b.midY) <= min(26, max(a.height, b.height) * 0.65)
        }
        return !trail.isEmpty && trail.first == other.trail.first
    }
}

enum Plan: Equatable {
    case profile(Int), enter(Int), claim(Int), done(Int?), stop(String)
}

struct Rules {
    let app: Target
    let items: [Item]

    static func activityURL(_ raw: String) -> Bool {
        guard let u = URL(string: raw), u.scheme == "https", u.port == nil || u.port == 443, u.user == nil, u.password == nil,
              let host = u.host?.lowercased(), host == "doubao.com" || host == "www.doubao.com" else { return false }
        return ["/pc/agent-explore", "/pc/agent-explore/"].contains(u.path)
    }

    static let profileIDs = ["user-avatar","profile-avatar","user-menu-button","avatar-button","user-profile-button",
                             "office-shell__account-trigger","user-menu-trigger","user-menu-trigger--workbuddy",
                             "user-menu-trigger--workbuddy-collapsed","sidebar-user-avatar","sidebar-user-info"]
    static let stationIDs = ["wb-slot--menu-signin","wb-slot--avatar-top","daily-checkin","daily-checkin-title",
                             "daily-checkin--menu-banner","daily-checkin--bubble","daily-checkin-btn-primary",
                             "fuel-expanded-claim","fuel-expanded","fuel-collapsed","user-menu-enterprise-badge"]
    static let profiles = ["用户头像","个人头像","头像","用户菜单","我的账号","个人中心","账号菜单","账户菜单","用户信息"]
    static var doubaoAccountDisplayName: String? {
        guard let configured = ProcessInfo.processInfo.environment["MAC_CHECKIN_DOUBAO_NAME"] else { return nil }
        let value = configured.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 80,
              !value.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else { return nil }
        let compact = value.filter { !$0.isWhitespace }
        return compact.isEmpty ? nil : compact
    }

    static var doubaoAccountConfigured: Bool {
        doubaoAccountDisplayName != nil
    }

    static var account: [String] {
        doubaoAccountDisplayName.map { [$0] } ?? []
    }
    static let menus = ["免费用豆包工作","免费用豆包"]
    static let buddyEntries = ["Buddy加油站","Buddy加油站签到领积分","展开Buddy加油站详情","展开Buddy加油站"]
    static let completeLabels = ["已签到","已签","今日已签到","今日已签","今日已领取","今日已领","今天已领",
                                 "今日礼包已到账","签到成功","每日签到已完成","每日签到已签到"]

    var hasAccount: Bool {
        items.contains { item in
            if app == .doubao {
                guard let name = Self.doubaoAccountDisplayName else { return false }
                return !item.activity && item.text == name
            }
            return ["个人版","个人账号","个人账户","个人空间","当前个人版"].contains(item.text)
        }
    }

    func value(_ item: Item) -> Int? {
        let s = item.text
        let pattern = "^(?:每日)?签到成功[!！,，。:：]*(?:已)?(?:获得|领取|到账|获赠)?[+＋]?([0-9]{1,7})(?:个)?(?:活动赠送)?"
            + (app == .workbuddy ? "(?:通用积分|积分|Credits)" : "额度") + "(?:已到账)?[。！!]?$"
        guard let r = try? NSRegularExpression(pattern: pattern),
              let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let range = Range(m.range(at: 1), in: s) else { return nil }
        return Int(s[range])
    }

    static func buddySuccess(_ text: String) -> Int? {
        let pattern = "^领取成功[!！,，]获得[+＋]?[1-9][0-9]{0,6}(通用积分|积分|Credits)[!！。]?$"
        guard text.range(of:pattern,options:.regularExpression) != nil else { return nil }
        return Int(text.filter { $0.isNumber })
    }

    // Only an explicit dated credit on the daily row counts as a receipt.
    // Do not infer it from the amount available, a balance or a check mark.
    func dailyCredit(_ item: Item) -> Int? {
        let units = app == .workbuddy ? "(?:通用积分|积分|Credits)" : "额度"
        let pattern = "^(?:今日(?:每日)?签到(?:奖励)?(?:已到账|获得|已领取)|今日已领取?|今日签到入账)[：:，,]?[+＋]?[0-9]{1,7}" + units + "(?:已到账)?[!！。✓✔]?$"
        guard item.text.range(of:pattern,options:.regularExpression) != nil else { return nil }
        return Int(item.text.filter { $0.isNumber })
    }

    // A local Chromium sidebar card is independent of /pc/agent-explore.
    // These markers are assigned by Access only in a verified native shell.
    private func sidebarPlan(submitted: Bool) -> Plan? {
        let cardItems = items.filter { $0.card != nil }
        let notices = items.filter { $0.notice && !$0.activity }
        let cards = Set(cardItems.compactMap(\.card))
        guard !cards.isEmpty || (submitted && !notices.isEmpty) else { return nil }
        guard cards.count <= 1 else { return .stop("签到卡片不唯一") }
        guard hasAccount else { return .stop("未确认豆包账号") }
        let completed = cardItems.contains {
            Self.completeLabels.contains($0.text) || dailyCredit($0) != nil ||
            $0.text.range(of:"^今日已签到[✓✔]?$",options:.regularExpression) != nil
        }
        let actions = cardItems.filter { $0.role == "AXButton" && $0.text == "立即签到" && $0.press == $0.key }
        let buttons = Set(actions.compactMap(\.press))
        let success = cardItems + (submitted ? notices : [])
        var receipts = Set(success.compactMap { value($0) ?? dailyCredit($0) })
        let acknowledged = submitted && success.contains { ["签到成功","签到成功！","今日签到成功","每日签到成功"].contains($0.text) }
        if submitted {
            for item in success where item.text.range(of:"^(?:今日|每日)?签到成功[！!，,：:]*(?:已)?(?:获得|领取|到账|获赠)?[+＋]?[0-9]{1,7}(?:个)?(?:豆包工作|活动赠送)?额度(?:已到账)?[。！!]?$",options:.regularExpression) != nil {
                if let amount = Int(item.text.filter({ $0.isNumber })) { receipts.insert(amount) }
            }
            // A split amount is only valid in the same transient success notice,
            // never the persistent card with its advertised amount.
            for item in notices where item.text.range(of:"^(?:已获得|获得|到账|已领取|[+＋])[0-9]{1,7}(?:个)?(?:豆包工作|活动赠送)?额度(?:已到账)?[！!]?$",options:.regularExpression) != nil {
                if notices.contains(where: { ["签到成功","签到成功！","今日签到成功","每日签到成功"].contains($0.text) &&
                        $0.near(item,2) }), let amount = Int(item.text.filter({ $0.isNumber })) {
                    receipts.insert(amount)
                }
            }
        }
        let activity = items.filter(\.activity)
        let otherDone = activity.contains { row in
            row.text == "每日签到" && activity.contains { row.sameRow($0) &&
                (Self.completeLabels.contains($0.text) || $0.checked || ["✓","✔","已完成"].contains($0.text)) }
        }
        if receipts.count > 1 { return .stop("签到回执冲突") }
        if completed || acknowledged || !receipts.isEmpty || otherDone {
            guard buttons.isEmpty else { return .stop("签到状态冲突") }
            return .done(receipts.first)
        }
        if submitted { return .stop("等待签到回执") }
        if cardItems.contains(where: { item in
            ["付费","购买","充值","邀请","抽奖","同意","订阅","验证","积分","金币","现金","开通","补签"].contains(where:item.text.contains)
        }) { return .stop("签到卡片包含其他活动") }
        guard !buttons.isEmpty else { return nil }
        guard buttons.count == 1, let button = actions.first, let root = button.card,
              button.trail.first == root else { return .stop("未识别唯一签到卡按钮") }
        let labels = cardItems.filter { item in
            item.role == "AXStaticText" && item.trail.prefix(2).contains(root) && item.text.hasPrefix("今日签到") &&
            item.text.count <= 36 && !item.text.contains("成功") && !item.text.contains("已领") &&
            !item.text.contains("已签") && !item.text.contains("结束") && !item.text.contains("明日")
        }
        guard Set(labels.map(\.key)).count == 1 else { return .stop("今日签到说明不明确") }
        return .claim(button.key)
    }

    func choose(accountSeen: Bool = false, entered: Bool = false, submitted: Bool = false) -> Plan {
        if app == .doubao && !Self.doubaoAccountConfigured { return .stop("缺少本机确认的豆包账号显示名") }
        if items.contains(where: { item in
            ["请先登录","扫码登录","登录后领取","安全验证","请完成验证","验证身份","滑动验证",
             "选择账号","切换至企业版后","活动已结束","本活动已下线","请先同意"].contains(where: item.text.contains)
                || ["验证码","登录/注册","企业版","团队版","企业空间","企业账号","企业账户"].contains(item.text)
                || item.identifier == "user-menu-enterprise-badge"
        }) { return .stop("登录、验证或资格需要确认") }

        if app == .doubao, let plan = sidebarPlan(submitted:submitted) { return plan }
        func controls(_ candidates: [Item]) -> [Int] { Array(Set(candidates.compactMap(\.press))) }
        let buttons = items.filter { $0.press != nil && !$0.activity }
        let profiles = controls(buttons.filter {
            Self.profiles.contains($0.text) || (app == .doubao && Self.doubaoAccountDisplayName == $0.text)
                || Self.profileIDs.contains($0.identifier)
        })
        let entries = controls(buttons.filter {
            app == .doubao ? Self.menus.contains($0.text) : Self.buddyEntries.contains($0.text)
        })
        let trusted = hasAccount || accountSeen
        let panel = items.filter { app == .workbuddy || $0.activity }
        let daily = panel.filter { item in
            if app == .doubao {
                return ["每日签到","每日签到已完成","每日签到已签到"].contains(item.text)
                    || item.text.range(of:"^每日签到[+＋]?[0-9]{1,7}(?:额度)?$",options:.regularExpression) != nil
            }
            return item.text == "Buddy加油站" || item.text == "Buddy加油站今日已签到"
                || item.text == "Buddy加油站今日已领" || item.text == "Buddy加油站今日已领取"
                || item.text.range(of:"^Buddy加油站[·•]?[0-9]{1,3}期(?:今日可领|每日可领|今日已领)?[0-9]{0,7}(?:通用积分|积分|Credits)?$",options:.regularExpression) != nil
        }
        func inPanel(_ item: Item) -> Bool {
            daily.contains { app == .doubao ? $0.sameRow(item) : $0.near(item, 4) }
        }
        let today = panel.filter { item in
            guard inPanel(item), item.text.count < 54 else { return false }
            return ["今日可领","每日可领","每日签到","今日签到","今日免费领取","每日免费领取"].contains(where:item.text.contains)
        }
        let complete = panel.contains { item in
            guard inPanel(item) else { return false }
            if Self.completeLabels.contains(item.text) || dailyCredit(item) != nil { return true }
            if item.text.range(of:"^[✓✔]?(?:今日已领取?|今日已签到|今天已领)[✓✔]?$",options:.regularExpression) != nil { return true }
            if app == .workbuddy {
                return ["Buddy加油站今日已签到","Buddy加油站今日已领","Buddy加油站今日已领取"].contains(item.text)
            }
            return item.checked || ["已完成","✓","✔","完成对勾"].contains(item.text)
        }
        let inside = app == .doubao ? !panel.isEmpty : (!daily.isEmpty && (!today.isEmpty || complete ||
                    panel.contains { inPanel($0) && $0.identifier == "fuel-expanded-claim" } ||
                    (submitted && panel.contains { value($0) != nil })))
        if !inside {
            if !entered, entries.count == 1, app == .workbuddy || trusted { return .enter(entries[0]) }
            if !entered, entries.isEmpty, profiles.count == 1 { return .profile(profiles[0]) }
            if app == .doubao, !trusted, !entries.isEmpty { return .stop("未确认豆包账号") }
            return .stop("未识别唯一活动入口")
        }
        if app == .doubao && !trusted { return .stop("未确认豆包账号") }
        guard !daily.isEmpty else { return .stop("未识别每日签到行") }
        let claims = controls(panel.filter { item in
            guard item.press != nil, inPanel(item) else { return false }
            if app == .doubao {
                return ["签到","立即签到","去签到","领取","立即领取","签到领取","点击签到"].contains(item.text)
            }
            let sameDailyWidget = item.role == "AXButton" && today.contains { label in
                label.near(item,3) && ["今日可领","每日可领","今日免费领取","每日免费领取"].contains(where:label.text.hasPrefix)
            } && daily.contains { $0.near(item,3) } && !panel.contains {
                $0.near(item,3) && ["邀请","大奖","充值","连续签到","开通","升级"].contains(where:$0.text.contains)
            }
            let specificallyDaily = item.identifier == "fuel-expanded-claim" || sameDailyWidget ||
                today.contains { $0.sameRow(item) || (item.identifier == "daily-checkin-btn-primary" && $0.near(item,3)) }
            return specificallyDaily && ["立即领取","立即领取→","领取","签到","立即签到","签到领取","领取积分"].contains(item.text)
        })
        // An explicit "already claimed" marker in the official current
        // account's daily panel is sufficient to stop without pressing.
        let local = panel.filter { inPanel($0) }
        var receipts = Set(local.compactMap { dailyCredit($0) ?? value($0) })
        if app == .workbuddy && complete && local.contains(where:{ $0.press != nil &&
           ["立即领取","立即领取→","领取","领取积分","签到","立即签到"].contains($0.text) }) {
            return .stop("签到状态冲突")
        }
        if submitted && app == .workbuddy {
            // A detached success toast also needs the current daily widget to
            // have changed to claimed after this exact submission.
            for item in panel where inPanel(item) || (complete && item.notice) {
                if let amount = Self.buddySuccess(item.text) { receipts.insert(amount) }
            }
        } else if app == .workbuddy && !complete &&
                    panel.contains(where:{ $0.notice && Self.buddySuccess($0.text) != nil }) {
            return .stop("等待上一次领取提示消失")
        }
        if receipts.count > 1 || ((!receipts.isEmpty || complete) && !claims.isEmpty) { return .stop("签到状态冲突") }
        if let amount = receipts.first { return .done(amount) }
        if complete { return .done(nil) }
        guard trusted else { return .stop("未确认个人版账号") }
        guard claims.count == 1 else { return .stop("没有唯一可用的签到按钮") }
        return .claim(claims[0])
    }
}
