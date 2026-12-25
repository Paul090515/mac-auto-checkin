import Foundation

protocol DailyScreen {
    associatedtype Frame
    func snapshot() throws -> Frame
    func items(in frame: Frame) -> [Item]
    func same(_ a: Frame, _ key: Int, _ b: Frame, _ newKey: Int) -> Bool
    func press(_ key: Int, in frame: Frame) throws
    func didEnter()
}

extension Access: DailyScreen {
    func items(in frame: Surface) -> [Item] { frame.items }
    func same(_ a: Surface, _ key: Int, _ b: Surface, _ newKey: Int) -> Bool {
        a.sameButton(key, b, newKey)
    }
    func press(_ key: Int, in frame: Surface) throws {
        _ = try front()
        try frame.press(key)
        steps.append(entered ? "action" : "navigation")
    }
    func didEnter() { entered = true }
}

struct Outcome: Codable {
    let day: String
    let state: String
    let detail: String
    let amount: Int?
    let timestamp: Date
    let verification: StatementReview?
    init(_ day: String, _ state: String, _ detail: String, _ amount: Int? = nil,
         timestamp: Date = Date(), verification: StatementReview? = nil) {
        self.day = day
        self.state = state
        self.detail = detail
        self.amount = amount
        self.timestamp = timestamp
        self.verification = verification
    }
}

func beijingDay(_ at: Date = Date()) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    let c = calendar.dateComponents([.year,.month,.day], from: at)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}

// A transaction starts only on an app activation. All waits below are bounded
// to that one event and stop if the user changes the foreground application.
func checkDaily<Screen: DailyScreen>(_ app: Target, day: String, screen: Screen,
                                    record: (String) throws -> LedgerRecord,
                                    valid: () -> Bool, wait: (TimeInterval) -> Void) -> Outcome {
    var reserved = false
    var clicked = false
    var profileOpened = false
    var entered = false
    var accountSeen = false
    func evaluate(_ frame: Screen.Frame) -> Plan {
        let r = Rules(app: app, items: screen.items(in: frame))
        if r.hasAccount { accountSeen = true }
        return r.choose(accountSeen: accountSeen, entered: entered || clicked, submitted: clicked)
    }
    func verify() throws {
        if !valid() { throw Stop("已暂停、切换窗口或日期变化") }
    }
    func read(_ op: String) throws -> String {
        let saved = try record(op)
        guard saved.day == day else { throw Stop("签到日期已变更") }
        return saved.state
    }
    func done(_ amount: Int?) throws -> Outcome {
        try verify()
        let state = try read(clicked ? "confirm" : "already")
        guard state == (clicked ? "confirmed" : "already") || state == "confirmed" else {
            throw Stop("本地状态有变化")
        }
        let label = clicked ? "已签到" : "已签，已跳过"
        let detail = amount.map { label + "，到账 \($0) " + app.unit } ?? (clicked ? "已签，到账数未显示" : label)
        return Outcome(day, state, detail, amount)
    }
    do {
        try verify()
        let initial = try read("status")
        if initial == "already" || initial == "confirmed" { return Outcome(day, initial, "今日已签，已跳过") }
        if initial == "expired" { return Outcome(day, "expired", "本期已停止") }
        guard initial == "ready" || initial == "pending" else { throw Stop("本地记录异常") }

        var last = "无法识别签到入口"
        for pass in 0..<7 {
            try verify()
            var frame: Screen.Frame
            do { frame = try screen.snapshot() }
            catch let reason as Stop where reason.reason == "等待应用窗口" && pass < 3 {
                wait(0.65)
                continue
            }
            let plan = evaluate(frame)
            switch plan {
            case .done(let amount):
                return try done(amount)
            case .profile(let key), .enter(let key):
                if case .profile = plan {
                    if profileOpened || entered { last = "未识别活动菜单"; wait(0.45); continue }
                    profileOpened = true
                } else {
                    if entered { throw Stop("未进入活动页") }
                    entered = true
                }
                try verify()
                try screen.press(key, in: frame)
                if entered { screen.didEnter() }
                wait(entered ? 0.95 : 0.5)
            case .stop(let why):
                last = why
                if why.contains("验证") || why.contains("冲突") { throw Stop(why) }
                wait(0.55)
            case .claim(let key):
                if initial == "pending" { return Outcome(day,"pending","上次结果不明，仅复核") }
                // Check again after loading settles, then acquire the shared
                // per-day reservation and validate the exact live element.
                wait(0.25)
                try verify()
                let second = try screen.snapshot()
                let next = evaluate(second)
                if case .done(let amount) = next { return try done(amount) }
                guard case .claim(let secondKey) = next, screen.same(frame,key,second,secondKey) else {
                    throw Stop("签到按钮有变化，未点击")
                }
                try verify()
                guard try read("reserve") == "reserved" else { throw Stop("已有签到记录，不再点击") }
                reserved = true
                let fresh = try screen.snapshot()
                let final = evaluate(fresh)
                if case .done(let amount) = final { return try done(amount) }
                guard case .claim(let finalKey) = final, screen.same(second,secondKey,fresh,finalKey) else {
                    throw Stop("提交前界面变化")
                }
                try verify()
                try screen.press(finalKey, in: fresh)
                clicked = true
                for delay in [0.32,0.55,0.85,1.25,1.8] {
                    wait(delay)
                    try verify()
                    let after = evaluate(try screen.snapshot())
                    if case .done(let amount) = after { return try done(amount) }
                    if case .stop(let reason) = after, reason.contains("验证") { break }
                }
                return Outcome(day,"pending","已点击，结果不明，未重试")
            }
        }
        throw Stop(last)
    } catch {
        if reserved { return Outcome(day,"pending",clicked ? "已点击，结果待核实" : "已预留，停止操作，仅复核") }
        let reason = (error as? Stop)?.reason ?? "本地记录不可用"
        return Outcome(day,"stopped",reason)
    }
}
