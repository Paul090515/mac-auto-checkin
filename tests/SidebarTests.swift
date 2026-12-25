import Foundation

private let account = Item(138, "Local Test Account", trail:[82,58,40,32],press:58)
private let action = Item(194, "立即签到",role:"AXButton",trail:[137,80,57,40,32],press:194,card:137)
private let marker = Item(237, "今日签到领额度",trail:[192,137,80,57,40],card:137)
private let ready = [account,action,marker]

private final class Sidebar: DailyScreen {
    var clicks = 0
    var frames: [[Item]]
    init(_ frames:[[Item]]) { self.frames = frames }
    func snapshot() throws -> [Item] { frames.count > 1 ? frames.removeFirst() : frames[0] }
    func items(in frame:[Item]) -> [Item] { frame }
    func same(_ a:[Item], _ x:Int, _ b:[Item], _ y:Int) -> Bool { x == y }
    func press(_ key:Int,in frame:[Item]) throws {
        precondition(key == 194 && clicks == 0)
        clicks += 1
    }
    func didEnter() { preconditionFailure("the sidebar button is not a navigation link") }
}

@main
struct SidebarTests {
    static func main() {
        setenv("MAC_CHECKIN_DOUBAO_NAME", "Local Test Account", 1)
        func plan(_ items:[Item],_ sent:Bool = false) -> Plan {
            Rules(app:.doubao,items:items).choose(submitted:sent)
        }
        func noClaim(_ data:[Item]) {
            if case .claim = plan(data) { preconditionFailure("unsafe candidate") }
        }
        precondition(plan(ready) == .claim(194))
        noClaim([marker,action])
        noClaim([account,action])
        noClaim([account,marker,Item(194,"立即签到",role:"AXButton",trail:[137],press:194)])
        noClaim([account,Item(237,"今日签到领取额度",trail:[137]),Item(194,"立即签到",role:"AXButton",trail:[137],press:194)])
        noClaim([account,action,Item(237,"今日签到抽奖",trail:[192,137],card:137)])
        noClaim(ready + [Item(195,"立即签到",role:"AXButton",trail:[137],press:195,card:137)])
        noClaim(ready + [Item(196,"今日已签到",trail:[137],card:137)])
        noClaim(ready + [Item(197,"安全验证",trail:[137],card:137)])
        noClaim([account,marker,Item(194,"立即签到",role:"AXButton",trail:[172],press:194,card:172)])
        noClaim([account,marker,Item(194,"立即签到",role:"AXButton",trail:[137],press:190,card:137)])
        noClaim([account,action,Item(237,"今日签到",trail:[999,998,997,137],card:137)])
        let done = [account,Item(239,"已签到",role:"AXButton",trail:[137],card:137)]
        precondition(plan(done) == .done(nil))
        let notice = [account,Item(240,"签到成功，获得 73 额度",role:"AXStaticText",trail:[234],notice:true)]
        precondition(plan(notice,true) == .done(73))
        let unrelated = [account,Item(240,"签到成功，获得 73 额度",role:"AXStaticText",trail:[234])]
        precondition(plan(unrelated,true) != .done(73))
        let split = [account,Item(241,"签到成功",trail:[244],notice:true),Item(242,"+42额度",trail:[244],notice:true)]
        precondition(plan(split,true) == .done(42))
        precondition(plan(done + [Item(250,"今日可领200额度",trail:[137],card:137)]) == .done(nil))
        let day = "2030-06-15"
        for (frames,initial,expected,numClicks,amount) in [
            ([ready,ready,ready,notice],"ready","confirmed",1,73 as Int?),
            ([done],"ready","already",0,nil),
            ([ready],"pending","pending",0,nil),
            ([ready,ready,ready,unrelated],"ready","pending",1,nil)
        ] {
            let mock = Sidebar(frames)
            var ops = [String]()
            let result = checkDaily(.doubao,day:day,screen:mock,record:{ op in
                ops.append(op)
                return LedgerRecord(state:["status":initial,"reserve":"reserved","confirm":"confirmed","already":"already"][op]!,day:day)
            },valid:{true},wait:{_ in})
            precondition(result.state == expected && result.amount == amount && mock.clicks == numClicks)
            precondition(ops.filter { $0 == "reserve" }.count == numClicks)
        }
        print("PASS signed Doubao sidebar, no chat controls, trusted receipt, one click, pending and signed skip")
    }
}
