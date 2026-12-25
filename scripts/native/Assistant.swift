import AppKit
import ApplicationServices
import IOKit

private func unlocked() -> Bool {
    let root = IORegistryGetRootEntry(kIOMainPortDefault)
    guard root != 0 else { return false }
    defer { IOObjectRelease(root) }
    guard let locked = IORegistryEntryCreateCFProperty(root, "IOConsoleLocked" as CFString,
        kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool, !locked else { return false }
    guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString,
        kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String:Any]] else { return false }
    return users.contains {
        $0["kCGSSessionOnConsoleKey"] as? Bool == true && $0["kCGSessionLoginDoneKey"] as? Bool == true &&
        ($0["kCGSSessionUserIDKey"] as? NSNumber)?.uint32Value == getuid()
    }
}

private let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/DailyCheckin", isDirectory: true)

private func prepareSupportDirectory() -> Bool {
    let files = FileManager.default
    do {
        if !files.fileExists(atPath:support.path) {
            try files.createDirectory(at:support,withIntermediateDirectories:true,
                                      attributes:[.posixPermissions:0o700])
        }
        let values = try support.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        let attributes = try files.attributesOfItem(atPath:support.path)
        let owner = attributes[.ownerAccountID] as? NSNumber
        guard values.isDirectory == true, values.isSymbolicLink != true,
              let owner, owner.uint32Value == getuid() else { return false }
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
        guard permissions & 0o077 == 0 else { return false }
        return true
    } catch { return false }
}

@main
final class Assistant: NSObject, NSApplicationDelegate {
    private let menu = HelperMenu()
    private let watch = RewardWindowWatch()
    private let store = RewardStore(root:support)
    private let worker = DispatchQueue(label:"local.daily-checkin.discovery.read",qos:.utility)
    private var observers: [NSObjectProtocol] = []
    private var generation = 0
    private var queued: DispatchWorkItem?
    private var lastTrusted = false
    private var problem: String?
    private var enabled: Bool { !UserDefaults.standard.bool(forKey:"discoveryOff") }

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["--self-test"] {
            guard Target.allCases.allSatisfy({ !RewardApp.canInspect(bundle:$0.mainID,path:$0.path) }),
                  RewardLabels.action("立即签到"), !RewardLabels.action("付费补签") else { exit(1) }
            print("discovery-only 2.1.0")
            return
        }
        if arguments == ["--status"] {
            guard let data = try? Data(contentsOf:support.appendingPathComponent("helper.json")) else { exit(1) }
            print(String(decoding:data,as:UTF8.self))
            return
        }
        guard arguments.isEmpty || arguments == ["--discover-only"] else { exit(2) }
        guard prepareSupportDirectory() else {
            fputs("Cannot prepare a private, user-owned support directory.\n",stderr)
            exit(2)
        }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = Assistant()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        menu.onQuit = { NSApp.terminate(nil) }
        menu.onShow = { [weak self] in self?.render() }
        menu.onToggleDiscovery = { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(self.enabled, forKey:"discoveryOff")
            self.render()
            self.observeFront()
        }
        menu.onIgnore = { [weak self] grant in
            guard let self else { return }
            do {
                try self.store.toggleIgnored(grant)
                self.problem = nil
            } catch { self.problem = "列表已变化或写入失败，请重新查看" }
            self.render()
            self.observeFront()
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            observers.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                self?.observeFront()
            })
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                self?.stopReading()
            })
        }
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName:Notification.Name("com.apple.screenIsLocked"),object:nil,queue:.main
        ) { [weak self] _ in self?.stopReading() })
        render()
        observeFront()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopReading()
        recordStatus(running:false)
    }

    private func recordStatus(running: Bool) {
        let status: [String:Any] = [
            "mode":"discovery-only", "version":"2.1.0", "pid":getpid(),
            "running":running, "listening":running, "enabled":enabled,
            "trusted":lastTrusted, "discovery":running && enabled && lastTrusted,
            "scheduled":false, "catchUp":false, "autoLaunch":false, "autoClaim":false
        ]
        if let data = try? JSONSerialization.data(withJSONObject:status,options:.sortedKeys) {
            try? data.write(to:support.appendingPathComponent("helper.json"),options:.atomic)
        }
    }

    private func render() {
        lastTrusted = AXIsProcessTrusted()
        if !lastTrusted || !enabled { stopReading() }
        let grants = try? store.grants()
        menu.render(grants:grants ?? [],trusted:lastTrusted,enabled:enabled,
                    error:grants == nil ? "无法读取候选列表，已停止识别" : problem)
        recordStatus(running:true)
    }

    private func stopReading() {
        generation &+= 1
        queued?.cancel()
        queued = nil
        watch.stop()
    }

    private func observeFront() {
        stopReading()
        if lastTrusted != AXIsProcessTrusted() { render() }
        guard enabled, lastTrusted, unlocked(), let current = NSWorkspace.shared.frontmostApplication,
              current.activationPolicy == .regular, !current.isHidden, !current.isTerminated,
              let bundle = current.bundleIdentifier, let path = current.bundleURL?.standardizedFileURL.path,
              RewardApp.canInspect(bundle:bundle,path:path),
              let grants = try? store.grants(),
              !grants.contains(where:{ $0.app.bundle == bundle && $0.choice == .ignored }) else { return }
        let pid = current.processIdentifier
        let token = generation
        watch.watch(pid:pid) { [weak self] in self?.inspect(current,token:token) }
        inspect(current,token:token)
    }

    // One bounded read per burst of window events. No recurring work.
    private func inspect(_ app: NSRunningApplication, token: Int) {
        guard generation == token, queued == nil, enabled else { return }
        let pid = app.processIdentifier
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token else { return }
            guard self.enabled, AXIsProcessTrusted(), unlocked(),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                self.stopReading()
                return
            }
            self.worker.async {
                let result: (RewardApp,RewardButton)? = {
                    guard AXIsProcessTrusted(), unlocked(), let identity = RewardApp.identify(app),
                          let items = try? RewardAccess(identity,pid:pid).read(),
                          case let .candidate(_,button) = Rewards.plan(items) else { return nil }
                    return (identity,button)
                }()
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.queued = nil
                    guard let (identity,button) = result, self.enabled, AXIsProcessTrusted(), unlocked(),
                          !app.isTerminated, !app.isHidden,
                          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                    do {
                        guard try self.store.discover(identity,button:button) else { return }
                        self.problem = nil
                    } catch { self.problem = "未能保存候选入口" }
                    self.render()
                }
            }
        }
        queued = task
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6,execute:task)
    }
}
