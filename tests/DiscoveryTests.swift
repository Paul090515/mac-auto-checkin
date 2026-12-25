import Foundation

@main
struct DiscoveryTests {
    static func main() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("Discovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at:base,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:base) }
        let store = RewardStore(root:base)
        let file = base.appendingPathComponent("reward-apps.json")
        let example = RewardApp(bundle:"org.example.Free",team:"A1B2C3D4E5",path:"/Applications/Free.app")
        precondition(example.discoverable)
        let rejected = ["com.bot.pc.doubao", "com.bot.pc.doubao.browser", "com.work.pc.doubao",
                        "com.tencent.WorkBuddy.mac", "com.tencent.workbuddy", "local.dailycheckin.helper",
                        "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "org.mozilla.firefox",
                        "com.1password.1password", "com.openai.codex", "com.tinyspeck.slackmacgap",
                        "com.tencent.xinWeChat", "com.microsoft.VSCode", "com.microsoft.teams2"]
        for id in rejected {
            precondition(!RewardApp.canInspect(bundle:id,path:example.path),id)
        }
        for path in ["/Applications/WorkBuddy.app","/Applications/Doubao.app","/Applications/豆包工作.app"] {
            precondition(!RewardApp.canInspect(bundle:example.bundle,path:path))
        }
        func row(_ id:Int,_ label:String,_ button:Bool = false) -> Item {
            Item(id,label,role:button ? "AXButton" : "AXStaticText",identifier:"hidden-account-value",
                 trail:[100],press:button ? id : nil,bounds:CGRect(x:80*id,y:20,width:80,height:25))
        }
        let items = [row(1,"每日签到任务"),row(2,"+20积分"),row(3,"立即签到",true)]
        guard case let .candidate(_,button) = Rewards.plan(items) else { fatalError("missing candidate") }
        precondition(Rewards.plan(items + [row(4,"邀请好友")]) == .blocked)
        precondition(Rewards.plan(items + [row(4,"考勤打卡")]) == .blocked)
        precondition(Rewards.plan(items + [row(4,"立即签到",true)]) == .blocked)
        precondition(Rewards.plan([items[2]]) == .none)
        precondition(Rewards.plan([items[0],items[1],row(3,"今日已领取")]) == .completed)
        let created = try store.discover(example,button:button)
        let again = try store.discover(example,button:button)
        let first = try store.grants()
        precondition(created && !again && first.count == 1 && first[0].choice == .pending)
        let stored = try String(contentsOf:file,encoding:.utf8)
        precondition(!stored.contains("hidden-account-value") && !stored.contains("+20积分"))
        try store.toggleIgnored(first[0])
        let ignored = try store.grants()
        precondition(ignored.first?.choice == .ignored)
        let repeatIgnored = try store.discover(example,button:button)
        precondition(!repeatIgnored)
        do { try store.toggleIgnored(first[0]); fatalError("stale menu entry accepted") } catch {}
        try store.toggleIgnored(ignored[0])
        let restored = try store.grants()
        precondition(restored == first)
        var old = first[0]
        old.choice = .enabled
        try JSONEncoder().encode([old]).write(to:file)
        try store.discover(example,button:button)
        let migrated = try store.grants()
        precondition(migrated == first)
        let bad = Data("broken".utf8)
        try bad.write(to:file)
        do { try store.discover(example,button:button); fatalError("overwrote corrupt list") } catch {}
        let after = try Data(contentsOf:file)
        precondition(after == bad)
        let written = try FileManager.default.contentsOfDirectory(atPath:base.path)
        precondition(written == ["reward-apps.json"])
        print("DiscoveryTests passed (scope, detection, duplicates, ignore, migration, corruption, no daily writes)")
    }
}
