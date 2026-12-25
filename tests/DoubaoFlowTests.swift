import Foundation
private final class MockDoubao: DailyScreen {
    typealias Frame = [Item]
    var presses: [Int] = []
    var manual = false
    var submitted = false
    var profile = false
    var inActivity = false
    func snapshot() throws -> Frame {
        if inActivity {
            let line = Item(4, "每日签到", trail: [8],activity: true)
            if submitted {
                return [line, Item(7,"签到成功，获得200额度", trail: [8], activity:true)]
            }
            if manual { return [line,Item(5,"已签到",trail:[8],activity:true)] }
            return [line,Item(6,"立即签到",role:"AXButton",trail:[8],press:6,activity:true)]
        }
        if profile { return [Item(2,"免费用豆包工作",role:"AXMenuItem",press:2)] }
        return [Item(1,"Local Test Account",role:"AXButton",press:1)]
    }
    func items(in frame: Frame) -> Frame { frame }
    func same(_ a: Frame, _ x: Int, _ b: Frame, _ y: Int) -> Bool { x == y }
    func press(_ key: Int, in frame: Frame) throws {
        presses.append(key)
        if key == 1 { profile = true }
        if key == 2 { inActivity = true }
        if key == 6 { submitted = true }
    }
    func didEnter() {}
}

@main
struct DoubaoFlowTests {
    static func main() {
        setenv("MAC_CHECKIN_DOUBAO_NAME", "Local Test Account", 1)
        for manual in [false,true] {
            let mock = MockDoubao()
            mock.manual = manual
            var ops = [String]()
            let out = checkDaily(.doubao, day: "2030-06-15", screen: mock, record: { op in
                ops.append(op)
                let states = ["status":"ready","reserve":"reserved","already":"already","confirm":"confirmed"]
                return LedgerRecord(state:states[op]!,day:"2030-06-15")
            }, valid: {true}, wait: {_ in})
            precondition(mock.presses == (manual ? [1,2] : [1,2,6]))
            precondition(ops == (manual ? ["status","already"] : ["status","reserve","confirm"]))
            precondition(out.amount == (manual ? nil : 200))
            precondition(out.state == (manual ? "already" : "confirmed"))
        }
        let a = Item(7,"每日签到",trail:[100,300],activity:true,bounds:CGRect(x:10,y:50,width:65,height:24))
        let b = Item(8,"立即领取",trail:[101,300],press:8,activity:true,bounds:CGRect(x:300,y:124,width:85,height:24))
        precondition(!a.sameRow(b))
        let c = Item(9,"签到",trail:[102,300],press:9,activity:true,bounds:CGRect(x:300,y:52,width:85,height:24))
        precondition(a.sameRow(c))
        let d = Rules(app:.workbuddy,items:[Item(10,"每日签到",role:"AXButton",press:10)])
        precondition(d.choose() == .stop("未识别唯一活动入口"))
        print("PASS Doubao menu, manual skip, confirmed amount, row geometry and no unguarded daily action")
    }
}
