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

private let home = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/DailyCheckin", isDirectory:true)

private struct Options {
    let target: Target
    let watch: Bool
    let review: Bool
    init?(_ args: [String]) {
        guard args.count == 3 || args.count == 4, let target = Target(rawValue:args[0]),
              ["--once","--on-open"].contains(args[1]), args[2] == "--confirm-free-claim",
              args.count == 3 || args[3] == "--verify-receipt" else { return nil }
        self.target = target
        watch = args[1] == "--on-open"
        review = args.count == 4
    }
}

private func paused(_ target: Target) -> Bool {
    ["paused","pause-" + target.rawValue].contains {
        FileManager.default.fileExists(atPath:home.appendingPathComponent($0).path)
    }
}

private func saveReceipt(_ result: Outcome, target: Target) throws {
    let directory = home.appendingPathComponent("receipts",isDirectory:true)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,
                                           attributes:[.posixPermissions:0o700])
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let path = directory.appendingPathComponent(result.day + "-" + target.rawValue + ".json")
    try encoder.encode(result).write(to:path,options:.atomic)
}

private func perform(_ options: Options, app: NSRunningApplication, day: String) -> Bool {
    let target = options.target
    let screen = Access(target, app.processIdentifier)
    let ledger = Ledger(root:URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent())
    let valid = {
        !paused(target) && beijingDay() == day && !app.isTerminated &&
        AXIsProcessTrusted() && unlocked() && (try? screen.front()) != nil
    }
    do {
        let state = try ledger.run("status",service:target.rawValue)
        guard state.day == day else { throw Stop("日期变更，已停止") }
        guard state.state == "ready" else {
            print(target.name, day, state.state, "已跳过")
            return ["confirmed","already"].contains(state.state)
        }
        guard valid() else { throw Stop("前台、权限或会话状态不符合要求") }
        defer { screen.finish() }
        try screen.prepare()
        let result = checkDaily(target,day:day,screen:screen,record:{ op in
            try ledger.run(op,service:target.rawValue,day:op == "status" ? nil : day)
        },valid:valid,wait:Thread.sleep(forTimeInterval:))
        print(target.name, day, result.state, result.detail)
        guard result.signed else { return false }
        try saveReceipt(result,target:target)
        if options.review && valid() {
            let checked = reviewStatement(target,outcome:result,screen:screen,
                                          valid:valid,wait:Thread.sleep(forTimeInterval:))
            try saveReceipt(checked,target:target)
            print(checked.detail)
        }
        return true
    } catch {
        print((error as? Stop)?.reason ?? "无法核对本机记录或写入回执，请检查状态，勿重复提交")
        return false
    }
}

@main
private final class Claim {
    private var attemptedDay: String?

    private func handle(_ app: NSRunningApplication?, options: Options) -> Bool {
        let target = options.target
        guard let app, Target.match(app.bundleIdentifier,app.bundleURL?.standardizedFileURL.path) == target,
              app.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier,
              !app.isHidden, !app.isTerminated, verified(app,target:target) else { return false }
        let today = beijingDay()
        guard attemptedDay != today, !paused(target), unlocked(), AXIsProcessTrusted() else { return false }
        attemptedDay = today
        defer { fflush(stdout) }
        return perform(options,app:app,day:today)
    }

    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let options = Options(args) else {
            print("mac-checkin (doubao|workbuddy) (--once|--on-open) --confirm-free-claim [--verify-receipt]")
            exit(args == ["--help"] ? 0 : 2)
        }
        umask(0o077)
        guard options.target != .doubao || Rules.doubaoAccountConfigured else {
            print("未配置有效的 MAC_CHECKIN_DOUBAO_NAME，已停止"); exit(2)
        }
        guard !paused(options.target) else { print("本机已暂停，保留暂停状态"); exit(2) }
        guard AXIsProcessTrusted() else { print("执行工具未获辅助功能授权，已停止"); exit(2) }
        let claim = Claim()
        if !options.watch {
            if !claim.handle(NSWorkspace.shared.frontmostApplication,options:options) {
                print("未确认完成。请核对前台客户端、账号、权限及今日记录。")
                exit(1)
            }
            return
        }
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        let observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main
        ) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            _ = claim.handle(app,options:options)
        }
        print("等待用户将 \(options.target.name) 切到前台。每天最多检查一轮，按 Ctrl+C 退出。")
        fflush(stdout)
        withExtendedLifetime(observer) { application.run() }
    }
}
