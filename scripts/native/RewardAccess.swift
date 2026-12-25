import AppKit
import ApplicationServices
import Security

extension RewardApp {
    private var requirement: SecRequirement? {
        guard valid else { return nil }
        var result: SecRequirement?
        let expression = "anchor apple generic and identifier \"\(bundle)\" and certificate leaf[subject.OU] = \"\(team)\""
        guard SecRequirementCreateWithString(expression as CFString,SecCSFlags(rawValue:0),&result) == errSecSuccess
            else { return nil }
        return result
    }

    static func identify(_ running: NSRunningApplication) -> RewardApp? {
        guard running.activationPolicy == .regular, !running.isTerminated, !running.isHidden,
              let id = running.bundleIdentifier, let url = running.bundleURL,
              let path = running.bundleURL?.standardizedFileURL.path,
              url.resolvingSymlinksInPath().path == path,
              RewardApp.canInspect(bundle:id,path:path) else { return nil }
        let flags = SecCSFlags(rawValue:0)
        var code: SecCode?
        var disk: SecStaticCode?
        var info: CFDictionary?
        let fields = [kSecGuestAttributePid as String:NSNumber(value:running.processIdentifier)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil,fields,flags,&code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code,flags,&disk) == errSecSuccess, let disk,
              SecCodeCopySigningInformation(disk,SecCSFlags(rawValue:kSecCSSigningInformation),&info) == errSecSuccess,
              let team = (info as? [String:Any])?[kSecCodeInfoTeamIdentifier as String] as? String else { return nil }
        let identity = RewardApp(bundle:id,team:team,path:path)
        guard identity.discoverable, let rule = identity.requirement,
              SecCodeCheckValidity(code,flags,rule) == errSecSuccess else { return nil }
        return identity
    }
}

final class RewardAccess {
    let identity: RewardApp
    private let pid: pid_t
    private let root: AXUIElement

    init(_ identity: RewardApp, pid: pid_t) {
        self.identity = identity
        self.pid = pid
        root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root,0.3)
    }

    private func currentWindow() throws -> AXUIElement {
        guard AXIsProcessTrusted(), let running = NSWorkspace.shared.frontmostApplication,
              running.processIdentifier == pid, RewardApp.identify(running) == identity,
              let focused = element(attr(root,"AXFocusedWindow")),
              attr(focused,"AXMinimized") as? Bool != true,
              attr(focused,"AXHidden") as? Bool != true else { throw Stop("前台应用或窗口已变化") }
        return focused
    }

    // Inspect visible labels in the focused window only. This type has no interaction methods.
    func read() throws -> [Item] {
        let focused = try currentWindow()
        guard let host = frame(focused) else { throw Stop("未找到可见窗口") }
        var result = [Item]()
        var todo: [(AXUIElement,[Int])] = [(focused,[])]
        var seen = Set<AXUIElement>()
        var index = 0
        let cutoff = ProcessInfo.processInfo.systemUptime + 3
        let attrs = ["AXRole","AXHidden","AXChildren","AXIdentifier","AXDOMClassList","AXDOMIdentifier"] as CFArray
        while index < todo.count {
            guard index < 1700, ProcessInfo.processInfo.systemUptime < cutoff else { throw Stop("窗口内容过多") }
            let key = index
            let (node, trail) = todo[index]
            index += 1
            if !seen.insert(node).inserted { continue }
            var owner: pid_t = 0
            guard AXUIElementGetPid(node,&owner) == .success, owner == pid else { continue }
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node,attrs,AXCopyMultipleAttributeOptions(rawValue:0),&values) == .success,
                  let fields = values as? [Any], fields.count == 6, let role = fields[0] as? String,
                  fields[1] as? Bool != true else { continue }
            if ["AXTextField","AXSecureTextField","AXComboBox","AXSearchField","AXTextArea","AXLink",
                "AXDocument","AXArticle","AXMenuBar","AXMenu","AXBrowser","AXOutline","AXTable",
                "AXCode","AXDockItem","AXRow","AXAttachment"].contains(role) { continue }
            if role == "AXWebArea" {
                let raw = attr(node,"AXURL")
                guard let url = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:)),
                      url.isFileURL, url.host?.isEmpty != false,
                      url.standardizedFileURL.path.hasPrefix(identity.path + "/Contents/Resources/") else { continue }
            }
            let ids = [fields[3] as? String ?? "",fields[5] as? String ?? ""] + (fields[4] as? [String] ?? [])
            if ids.contains(where:{ id in
                ["chat","message","conversation","editor","markdown","document","comment","password","webview",
                 "thread","article","email-body","prompt","notification"].contains(where:id.lowercased().contains)
            }) { continue }
            if ["AXButton","AXStaticText","AXHeading","AXStatus","AXAlert","AXCheckBox","AXGroup"].contains(role) {
                var labels = [attr(node,"AXTitle") as? String,attr(node,"AXDescription") as? String]
                if role == "AXStaticText" || role == "AXHeading" { labels.append(attr(node,"AXValue") as? String) }
                let texts = Set(labels.compactMap { $0 }.filter { !$0.isEmpty && $0.count <= 120 })
                if role == "AXButton", labels.compactMap({$0}).contains(where:{ $0.count > 120 }) { continue }
                let action = role == "AXButton" && texts.contains(where:RewardLabels.action)
                if action && (texts.contains(where:RewardLabels.unsafe) ||
                              texts.filter(RewardLabels.action).count != 1) { throw Stop("签到控件含多种操作") }
                for label in texts {
                    guard RewardLabels.action(label) || RewardLabels.daily(label) || RewardLabels.reward(label) ||
                          RewardLabels.complete(label) || RewardLabels.unsafe(label) ||
                          RewardLabels.pointsLabel(label) else { continue }
                    guard let rect = frame(node), host.contains(CGPoint(x:rect.midX,y:rect.midY)) else { continue }
                    let press = action && RewardLabels.action(label) && rect.width <= 520 &&
                        rect.height <= 125 && attr(node,"AXEnabled") as? Bool == true ? key : nil
                    result.append(Item(key,label,role:role,identifier:ids.prefix(2).joined(separator:"/"),
                                       trail:trail,press:press,bounds:rect,keepSpaces:true))
                }
            }
            if let children = fields[2] as? [AXUIElement], !children.isEmpty {
                guard trail.count < 40, todo.count + children.count <= 2200 else { throw Stop("界面层级过多") }
                let path = [key] + trail
                for child in children { todo.append((child,path)) }
            }
        }
        guard CFEqual(focused, try currentWindow()) else { throw Stop("窗口已变化") }
        return result
    }
}

// Watch only the current app's window lifecycle. No background window scans
// and no event-tap, keystroke or mouse monitoring.
final class RewardWindowWatch {
    private var observer: AXObserver?
    private var callback: (() -> Void)?
    func stop() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        callback = nil
    }
    func watch(pid: pid_t, changed: @escaping () -> Void) {
        stop()
        var object: AXObserver?
        guard AXObserverCreate(pid, { _,_,_,context in
            guard let context else { return }
            let watch = Unmanaged<RewardWindowWatch>.fromOpaque(context).takeUnretainedValue()
            watch.callback?()
        }, &object) == .success, let object else { return }
        let root = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for name in ["AXFocusedWindowChanged","AXWindowCreated","AXSheetCreated","AXLayoutChanged"] {
            AXObserverAddNotification(object,root,name as CFString,context)
        }
        callback = changed
        observer = object
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(object),.commonModes)
    }
    deinit { stop() }
}
