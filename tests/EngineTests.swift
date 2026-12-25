import Foundation

private struct TestFrame {
    let view: MockScreen.View
}

private final class MockScreen: DailyScreen {
    enum View {
        case claim(identity: Int)
        case complete(amount: Int)
        case unknown
        case inaccessible
    }

    private(set) var presses: [Int] = []
    private(set) var entries = 0
    var views: [View]
    var nextView = 0

    init(_ views: [View]) {
        self.views = views
    }

    func snapshot() throws -> TestFrame {
        guard nextView < views.count else {
            return TestFrame(view: views.last ?? .unknown)
        }
        defer { nextView += 1 }
        if case .inaccessible = views[nextView] {
            throw Stop("测试窗口不可用")
        }
        return TestFrame(view: views[nextView])
    }

    func items(in frame: TestFrame) -> [Item] {
        switch frame.view {
        case .claim(let identity):
            return [
                Item(9, "个人版"), Item(10, "Buddy加油站", trail: [100]),
                Item(11, "今日可领100积分", trail: [100]),
                Item(identity, "立即领取", role: "AXButton", identifier: "fuel-expanded-claim",
                     trail: [100], press: identity)
            ]
        case .complete(let amount):
            return [
                Item(9, "个人版"), Item(10, "Buddy加油站", trail: [100]),
                Item(11, "每日签到成功，获得\(amount)积分", trail: [100])
            ]
        case .unknown, .inaccessible:
            return [Item(10, "Buddy加油站", trail: [100])]
        }
    }

    func same(_ first: TestFrame, _ key: Int, _ second: TestFrame, _ newKey: Int) -> Bool {
        guard case .claim(let firstIdentity) = first.view,
              case .claim(let secondIdentity) = second.view else { return false }
        return key == firstIdentity && newKey == secondIdentity && firstIdentity == secondIdentity
    }

    func press(_ key: Int, in frame: TestFrame) throws {
        guard case .claim(let identity) = frame.view, identity == key else {
            throw Stop("模拟按钮已变化")
        }
        presses.append(key)
    }

    func didEnter() {
        entries += 1
    }
}

@main
struct EngineTests {
    static func main() throws {
        let tests: [(String, () throws -> Void)] = [
            ("claim and confirm receipt amount", testSuccessfulClaim),
            ("already signed is read only", testAlreadySigned),
            ("pending is read only", testPending),
            ("multiple claim buttons stop", testMultipleButtons),
            ("expired stops before screen access", testExpired),
            ("changed button before reserve stops", testChangedBeforeReserve),
            ("changed screen after reserve does not click", testChangedAfterReserve),
            ("unknown result remains pending", testUnknownResult),
            ("foreground change does not retry", testForegroundChange)
        ]
        for (name, test) in tests {
            do {
                try test()
                print("PASS \(name)")
            } catch {
                fputs("FAIL \(name)\n", stderr)
                throw error
            }
        }
        print("All \(tests.count) Engine tests passed")
    }

    private static func testSuccessfulClaim() throws {
        let screen = MockScreen([.claim(identity: 31), .claim(identity: 31), .claim(identity: 31),
                                .complete(amount: 100)])
        var ledgerState = "ready"
        var operations: [String] = []
        let outcome = run(screen, initial: "ready", state: &ledgerState, operations: &operations)
        try expect(outcome.state == "confirmed")
        try expect(outcome.amount == 100)
        try expect(outcome.detail.contains("100 积分"))
        try expect(screen.presses == [31])
        try expect(operations == ["status", "reserve", "confirm"])
    }

    private static func testAlreadySigned() throws {
        let screen = MockScreen([.claim(identity: 41)])
        var state = "already"
        var operations: [String] = []
        let outcome = run(screen, initial: "already", state: &state, operations: &operations)
        try expect(outcome.state == "already")
        try expect(screen.presses.isEmpty)
        try expect(operations == ["status"])
        try expect(screen.nextView == 0)
    }

    private static func testPending() throws {
        let screen = MockScreen([.claim(identity: 42)])
        var state = "pending"
        var operations: [String] = []
        let outcome = run(screen, initial: "pending", state: &state, operations: &operations)
        try expect(outcome.state == "pending")
        try expect(screen.presses.isEmpty)
        try expect(operations == ["status"])
    }

    private static func testMultipleButtons() throws {
        let screen = MultiButtonScreen()
        var operations: [String] = []
        let outcome = checkDaily(.workbuddy, day: beijingDay(), screen: screen,
                                 record: { operation in
                                     operations.append(operation)
                                     return LedgerRecord(state: "ready", day: beijingDay())
                                 },
                                 valid: { true },
                                 wait: { _ in })
        try expect(outcome.state == "stopped")
        try expect(screen.presses == 0)
        try expect(operations == ["status"])
    }

    private static func testExpired() throws {
        let screen = MockScreen([.claim(identity: 51)])
        var state = "expired"
        var operations: [String] = []
        let outcome = run(screen, initial: "expired", state: &state, operations: &operations)
        try expect(outcome.state == "expired")
        try expect(screen.nextView == 0)
        try expect(screen.presses.isEmpty)
        try expect(operations == ["status"])
    }

    private static func testChangedBeforeReserve() throws {
        let screen = MockScreen([.claim(identity: 61), .claim(identity: 62)])
        var state = "ready"
        var operations: [String] = []
        let outcome = run(screen, initial: "ready", state: &state, operations: &operations)
        try expect(outcome.state == "stopped")
        try expect(screen.presses.isEmpty)
        try expect(operations == ["status"])
    }

    private static func testChangedAfterReserve() throws {
        let screen = MockScreen([.claim(identity: 71), .claim(identity: 71), .claim(identity: 72)])
        var state = "ready"
        var operations: [String] = []
        let outcome = run(screen, initial: "ready", state: &state, operations: &operations)
        try expect(outcome.state == "pending")
        try expect(screen.presses.isEmpty)
        try expect(operations == ["status", "reserve"])
    }

    private static func testUnknownResult() throws {
        let screen = MockScreen([.claim(identity: 81), .claim(identity: 81), .claim(identity: 81),
                                .unknown, .unknown, .unknown, .unknown, .unknown])
        var state = "ready"
        var operations: [String] = []
        let outcome = run(screen, initial: "ready", state: &state, operations: &operations)
        try expect(outcome.state == "pending")
        try expect(outcome.detail.contains("结果不明"))
        try expect(screen.presses == [81])
        try expect(operations == ["status", "reserve"])
    }

    private static func testForegroundChange() throws {
        let screen = MockScreen([.claim(identity: 91), .claim(identity: 91), .claim(identity: 91)])
        var state = "ready"
        var operations: [String] = []
        var validations = 0
        let outcome = checkDaily(.workbuddy, day: beijingDay(), screen: screen,
                                 record: { operation in
                                     operations.append(operation)
                                     if operation == "reserve" { state = "pending" }
                                     return LedgerRecord(state: operation == "reserve" ? "reserved" : state,
                                                         day: beijingDay())
                                 },
                                 valid: {
                                     validations += 1
                                     return validations < 5
                                 },
                                 wait: { _ in })
        try expect(outcome.state == "pending")
        try expect(screen.presses.isEmpty)
        try expect(operations == ["status", "reserve"])
    }

    private static func run(_ screen: MockScreen, initial: String, state: inout String,
                           operations: inout [String]) -> Outcome {
        checkDaily(.workbuddy, day: beijingDay(), screen: screen,
                   record: { operation in
                       operations.append(operation)
                       if operation == "reserve" {
                           guard state == "ready" else { return LedgerRecord(state: state, day: beijingDay()) }
                           state = "pending"
                           return LedgerRecord(state: "reserved", day: beijingDay())
                       }
                       if operation == "confirm" {
                           guard state == "pending" else { return LedgerRecord(state: state, day: beijingDay()) }
                           state = "confirmed"
                       } else if operation == "already" {
                           state = "already"
                       } else {
                           state = initial
                       }
                       return LedgerRecord(state: state, day: beijingDay())
                   },
                   valid: { true },
                   wait: { _ in })
    }

    private static func expect(_ condition: Bool) throws {
        guard condition else { throw TestFailure.failed }
    }
}

private final class MultiButtonScreen: DailyScreen {
    struct Frame { let items: [Item] }
    private(set) var presses = 0
    func snapshot() throws -> Frame {
        Frame(items: [
            Item(9, "个人版"), Item(10, "Buddy加油站", trail: [100]),
            Item(11, "今日可领100积分", trail: [100]),
            Item(21, "立即领取", role: "AXButton", identifier: "fuel-expanded-claim",
                 trail: [100], press: 21),
            Item(22, "签到", role: "AXButton", trail: [100], press: 22)
        ])
    }
    func items(in frame: Frame) -> [Item] { frame.items }
    func same(_ a: Frame, _ key: Int, _ b: Frame, _ newKey: Int) -> Bool { key == newKey }
    func press(_ key: Int, in frame: Frame) throws { presses += 1 }
    func didEnter() {}
}

private enum TestFailure: Error {
    case failed
}
