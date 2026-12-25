import Foundation

// Receipt evidence is separate from the irreversible per-day submission record.
struct StatementReview: Codable {
    enum Status: String, Codable { case verified, unavailable, interrupted, conflict }
    let status: Status
    let checkedAt: Date
    let attempts: Int
    let readerVersion: Int?
    let route: [String]
    let reason: String
    let time: String?
    let originalAmount: Int?
    let statementAmount: Int?
}

extension Outcome {
    var signed: Bool { state == "confirmed" || state == "already" }
    var mayReview: Bool { signed && verification?.status != .verified }
    var needsReview: Bool {
        mayReview && verification?.status != .conflict &&
            ((verification?.attempts ?? 0) < 2 || verification?.readerVersion != 3)
    }

    func reviewed(_ app: Target, route: [String], receipt: StatementReceipt? = nil,
                  reason: String = "", interrupted: Bool = false) -> Outcome {
        guard mayReview else { return self }
        let original = verification?.originalAmount ?? amount
        let label = state == "confirmed" ? "已签到" : "已签，已跳过"
        let status: StatementReview.Status
        let detail: String
        let value: Int?
        if let receipt, let original, receipt.amount != original {
            status = .conflict
            detail = label + "，明细与回执不符，待核实"
            value = nil
        } else if let receipt {
            status = .verified
            detail = label + "，明细到账 \(receipt.amount) " + app.unit
            value = receipt.amount
        } else {
            if verification?.status == .conflict { return self }
            status = interrupted ? .interrupted : .unavailable
            detail = label + (original.map { "，回执 \($0) " + app.unit + "，明细待核实" } ?? "，到账待核实")
            value = original
        }
        let review = StatementReview(status: status, checkedAt: Date(),
            attempts: (verification?.attempts ?? 0) + 1, readerVersion:3, route: route, reason: reason,
            time: receipt?.time, originalAmount: original, statementAmount: receipt?.amount)
        return Outcome(day, state, detail, value, timestamp: timestamp, verification: review)
    }
}

// Only an actual AXRow or closely aligned sibling cells can form one transaction.
// Never assemble fields from a page-wide string or adjacent rows.
enum StatementRows {
    static func receipt(app: Target, day: String, surface: Surface) -> StatementReceipt? {
        let candidates = surface.items.filter {
            !$0.activity && $0.card == nil && !$0.notice && !$0.text.isEmpty &&
                ["AXStaticText","AXCell","AXRow","AXGroup","AXLink","AXText","AXButton"].contains($0.role)
        }
        let parents = Set(candidates.flatMap(\.trail))
        let cells = candidates.filter { !parents.contains($0.key) }
        func row(_ item: Item) -> Int? {
            ([item.key] + item.trail).first(where: surface.rows.contains)
        }
        func together(_ a: Item, _ b: Item) -> Bool {
            if a.key == b.key { return true }
            if let r = row(a) { return r == row(b) }
            guard row(b) == nil, a.near(b, 3), let x = a.bounds, let y = b.bounds else { return false }
            return abs(x.midY - y.midY) <= min(10, min(x.height, y.height) * 0.6)
                && max(x.height,y.height) < 70
        }
        var receipts = [StatementReceipt]()
        var seen = Set<Set<Int>>()
        for anchor in cells where anchor.text.contains("签到") ||
            (app == .workbuddy && anchor.text.contains("Buddy加油站")) {
            let fields = cells.filter { together(anchor, $0) }
            guard seen.insert(Set(fields.map(\.key))).inserted else { continue }
            let ordered = fields.sorted {
                if let a = $0.bounds, let b = $1.bounds, a.minX != b.minX { return a.minX < b.minX }
                return $0.key < $1.key
            }
            // Keep numeric cells separate, even when the amount precedes the date.
            let text = ordered.map(\.text).joined(separator: "|")
            if let value = StatementParser.receipt(app: app, day: day, line: text) {
                receipts.append(value)
            }
        }
        return receipts.count == 1 ? receipts.first : nil
    }
}

protocol StatementScreen {
    func prepareStatements() throws
    func reachedStatementStep(_ label: String) throws
    func statementSnapshot() throws -> Surface
    func openStatementSettings(valid: () -> Bool) throws -> Bool
    func same(_ a: Surface, _ key: Int, _ b: Surface, _ newKey: Int) -> Bool
    func press(_ key: Int, in frame: Surface) throws
}

extension Access: StatementScreen {}

// This path has no ledger-write or claim callback. It can only follow exact,
// re-identified menu destinations in the still-active signed client.
func reviewStatement<Screen: StatementScreen>(_ app: Target, outcome: Outcome, screen: Screen,
                                              valid: () -> Bool, wait: (TimeInterval) -> Void) -> Outcome {
    guard outcome.mayReview else { return outcome }
    var route = [String]()
    let limit = ProcessInfo.processInfo.systemUptime + 32
    func live() -> Bool { valid() && ProcessInfo.processInfo.systemUptime < limit }
    func read() throws -> Surface {
        guard live() else { throw Stop("已暂停、超时或日期变化") }
        let surface = try screen.statementSnapshot()
        guard live(), !StatementNavigation.blocked(surface.items) else { throw Stop("状态变化或需要验证") }
        return surface
    }
    func receipt(_ frame: Surface) -> StatementReceipt? {
        guard StatementNavigation.isStatement(app:app, items:frame.items, route:route) else { return nil }
        return StatementRows.receipt(app:app, day:outcome.day, surface:frame)
    }
    var accountSeen = app == .workbuddy
    var menuTried = false
    var stalls = 0
    var reason = "未找到明细入口"
    do {
        guard live() else { throw Stop("已中断") }
        try screen.prepareStatements()
        wait(0.55)
        for _ in 0..<12 {
            let first = try read()
            if Rules(app:app, items:first.items).hasAccount { accountSeen = true }
            if !accountSeen {
                reason = "未核实当前账号"
            } else if let value = receipt(first) {
                wait(0.32)
                guard let second = receipt(try read()), value == second, live() else { throw Stop("明细已变化") }
                return outcome.reviewed(app, route:route, receipt:value)
            } else {
                let isStatement = StatementNavigation.isStatement(app:app, items:first.items, route:route)
                reason = isStatement ? "没有唯一的当天签到入账行" : "未找到明细入口"
                if app == .workbuddy && route.contains("套餐与积分") &&
                    !first.items.contains(where:{ $0.text != "套餐与积分" && $0.text.contains("积分") }) {
                    reason = "只读到设置导航，未读到积分内容区"
                }
                let step = StatementNavigation.next(app:app, items:first.items, route:route)
                let preferProfile = app == .workbuddy && step?.label == "账号菜单"
                let fallbackFromProfile = route == ["账号菜单"] && step == nil && stalls >= 1
                let useSettings = step.map { ["设置","账号菜单","系统设置","偏好设置"].contains($0.label) } ?? true
                if !menuTried && !isStatement && !preferProfile &&
                    ((route.isEmpty && useSettings) || fallbackFromProfile) {
                    menuTried = true
                    if try screen.openStatementSettings(valid:live) {
                        route.append("应用设置")
                        stalls = 0
                        wait(0.9)
                        guard live() else { throw Stop("已中断") }
                        try screen.reachedStatementStep("应用设置")
                        continue
                    }
                }
                if let step, !route.contains(step.label), route.count < 7 {
                    wait(0.16)
                    let second = try read()
                    guard let sameStep = StatementNavigation.next(app:app, items:second.items, route:route),
                          step.label == sameStep.label, screen.same(first,step.key,second,sameStep.key),
                          live() else { throw Stop("明细入口已变化") }
                    try screen.press(sameStep.key, in:second)
                    route.append(sameStep.label)
                    stalls = 0
                    wait(0.72)
                    guard live() else { throw Stop("已中断") }
                    try screen.reachedStatementStep(sameStep.label)
                    continue
                }
            }
            stalls += 1
            if stalls >= (route.isEmpty ? 3 : 5) { break }
            wait([0.65,1.1,1.65,2.1][stalls-1])
        }
        return outcome.reviewed(app, route:route, reason:reason)
    } catch {
        return outcome.reviewed(app, route:route, reason:(error as? Stop)?.reason ?? "核对中断", interrupted:true)
    }
}
