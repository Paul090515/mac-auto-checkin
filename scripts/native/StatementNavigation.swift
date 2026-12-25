import Foundation

struct StatementStep: Equatable {
    let key: Int
    let label: String
}

enum StatementNavigation {
    static let identifiers: Set<String> = [
        "statement-menu",
        "user-menu-trigger",
        "user-menu-trigger--workbuddy",
        "user-menu-trigger--workbuddy-collapsed",
        "office-shell__account-trigger",
        "user-menu-item--billing-credits",
        "user-menu-billing-cell--clickable",
        "subscription-usage",
        "subscription-usage-detail",
        "credits-detail",
        "credit-detail",
        "credit-records"
    ]

    private static let doubaoMain = [
        "订阅与额度管理", "订阅和额度管理", "订阅与额度", "额度管理", "额度状态",
        "额度中心", "豆包工作额度", "查看额度", "额度使用情况", "我的额度"
    ]
    private static let doubaoDetail = [
        "额度明细", "查看额度明细", "活动赠送额度", "活动赠送额度明细",
        "获得明细", "获取明细", "发放明细", "额度获取记录", "额度记录", "额度详情",
        "额度流水", "额度变动明细", "活动赠送额度记录", "赠送额度明细", "额度发放记录",
        "额度使用明细", "额度使用记录", "查看额度使用明细", "额度收支明细", "赠送额度记录",
        "活动额度明细", "额度变更记录", "活动赠送明细", "活动赠送记录", "额度获取明细",
        "额度发放明细", "额度变化明细", "额度消耗明细", "额度使用详情", "额度使用与获取明细"
    ]
    private static let workbuddyMain = [
        "套餐与积分", "套餐和积分", "订阅与用量", "订阅和用量",
        "查看积分余额", "积分余额", "积分管理"
    ]
    private static let workbuddyDetail = [
        "积分明细", "查看积分明细", "积分获取记录", "积分获得记录",
        "积分流水", "积分记录", "平台奖励积分", "积分详情", "奖励积分明细", "积分发放记录", "积分变动明细",
        "积分使用明细", "积分收支明细", "积分获取明细", "积分发放明细", "积分变动记录", "平台奖励积分明细"
    ]
    private static let incomeDetail = [
        "获得明细", "获取明细", "收入明细", "发放明细", "入账明细",
        "到账记录", "领取记录", "奖励明细", "获取记录", "收入记录", "获得记录", "发放记录",
        "入账记录", "领取明细", "奖励记录", "赠送明细", "发放与消耗", "获取", "收入", "获得", "入账", "发放"
    ]
    private static let quotaSections = ["活动赠送额度","活动赠送","赠送额度","活动额度","豆包工作额度","当前额度","我的额度","额度使用情况"]
    private static let pointsSections = ["平台奖励积分","奖励积分","可用积分","积分余额","当前积分","我的积分","剩余积分","积分使用情况"]
    private static let nearbyDetails = ["查看明细","明细","查看详情","详情","查看记录","查看全部明细"]
    private static let settings = ["设置", "系统设置", "偏好设置"]
    private static let loginOrRisk = [
        "请先登录", "扫码登录", "登录后查看", "登录后领取", "登录/注册",
        "安全验证", "请完成验证", "验证身份", "验证码", "滑动验证", "选择账号", "请先同意",
        "企业版", "团队版", "企业空间", "企业账号", "切换至企业版后"
    ]
    private static let prohibited = [
        "立即领取", "领取积分", "签到领取", "立即签到", "去签到",
        "购买", "立即购买", "充值", "付费", "支付", "开通", "订阅套餐",
        "升级", "兑换", "邀请", "去邀请", "账号管理", "更换账号",
        "改设置", "保存", "确定", "取消", "登录", "立即续费", "续费"
    ]
    static func blocked(_ items: [Item]) -> Bool {
        items.contains { item in
            loginOrRisk.contains(where: item.text.contains)
                || item.identifier == "user-menu-enterprise-badge"
                || item.text.contains("账号异常")
        }
    }

    static func displayCategory(_ label: String) -> String? {
        let normalized = canonical(label)
        return allAllowedLabels.contains(normalized) ? normalized : nil
    }

    static func detailCaption(app: Target, text: String) -> Bool {
        let value = canonical(text)
        guard value.count <= 32, value.contains(app.unit), !isProhibited(value) else { return false }
        let pattern = #"^(?:查看|查询|点击查看|前往查看)?(?:豆包工作|活动赠送|活动奖励|活动|赠送|平台奖励|奖励|免费|当前|可用|剩余|我的)?"# +
            app.unit + #"(?:[（(：:]?[0-9.,，/]{1,15}[）)]?)?(?:使用和获取|使用与获取|增减|收支|赠送|记录|使用|变化|变动|获取|发放|领取|消耗|余额|奖励)?(?:查看|查询|查看全部)?(?:明细|详情|记录|流水)$"#
        return value.range(of:pattern,options:.regularExpression) != nil
    }

    static func relevant(_ label: String) -> Bool {
        let value = canonical(label)
        if allAllowedLabels.contains(value) { return true }
        if (value.contains("明细") || value.contains("详情") || value.contains("记录")) &&
            (detailCaption(app:.doubao,text:value) || detailCaption(app:.workbuddy,text:value)) { return true }
        if ["可领", "待领", "领取按钮", "立即签到", "立即领取", "余额", "可用", "累计",
            "连续", "消耗", "扣除", "支出", "预计", "宣传", "邀请", "购买", "充值",
            "升级", "开通", "抽奖", "明日", "昨天", "昨日"].contains(where: value.contains) {
            return false
        }
        if ["每日签到", "签到奖励", "签到入账", "签到成功", "豆包工作签到",
            "Buddy加油站签到"].contains(where: value.contains) {
            return true
        }
        if value.range(of: "^(?:20[0-9]{2}[-/.年])?[0-9]{1,2}[-/.月][0-9]{1,2}日?(?:T?[0-9]{1,2}:[0-9]{2}(?::[0-9]{2})?)?$",
                       options: .regularExpression) != nil || value == "今天" || value == "今日" {
            return true
        }
        return value.range(of: "^[+＋]?[0-9]{1,8}(?:额度|积分|Credits)?$",
                           options: .regularExpression) != nil
    }

    static func isStatement(app: Target, items: [Item], route: [String]) -> Bool {
        guard !blocked(items) else { return false }
        let texts = Set(items.filter { !$0.activity }.map { canonical($0.text) })
        let detail = app == .doubao ? doubaoDetail : workbuddyDetail
        let category = app == .doubao ? "活动赠送额度" : "平台奖励积分"
        let sections = app == .doubao ? quotaSections : pointsSections
        let selected = route.contains(where:sections.contains) || route.contains(where:incomeDetail.contains) ||
            route.contains(where:nearbyDetails.contains) || route.contains(where:detail.contains)
        let headings = detail.filter { $0 != category && !incomeDetail.contains($0) }
        let detailPage = !texts.isDisjoint(with:headings)
        let incomePage = texts.contains(category) || !texts.isDisjoint(with:incomeDetail) ||
            (selected && !texts.isDisjoint(with:sections)) ||
            texts.contains("明细类型") || (app == .workbuddy && texts.contains("积分收入"))
        let hasSource = texts.contains { $0.contains("签到") || (app == .workbuddy && $0.contains("Buddy加油站")) }
        // A dated row by itself is never a statement. Require a statement title
        // together with a category, or an explicit destination just selected.
        let datedColumns = !texts.isDisjoint(with:["时间","日期","来源","明细类型","发放时间","获得时间","获取时间","变动时间"])
        if hasSource && ((detailPage && (incomePage || datedColumns || route.contains(where:headings.contains))) ||
                          (selected && (detailPage || incomePage)) ||
                          (texts.contains(category) && datedColumns)) { return true }
        if app == .workbuddy && uniqueRowAction(in:items,anchor:category,labels:["查看明细","明细","查看详情"]) != nil {
            return false
        }
        let hasDate = texts.contains {
            $0.range(of: #"^20[0-9]{2}[-/.年][0-9]{1,2}[-/.月][0-9]{1,2}"#,options:.regularExpression) != nil
        }
        return (selected && texts.contains("暂无记录")) ||
            (route.contains(category) && detailPage && incomePage && (datedColumns || hasDate))
    }

    static func next(app: Target, items: [Item], route: [String]) -> StatementStep? {
        guard !blocked(items), !isStatement(app: app, items: items, route: route) else { return nil }

        let main = app == .doubao ? doubaoMain : workbuddyMain
        let detail = app == .doubao ? doubaoDetail : workbuddyDetail
        let alreadyInSettings = route.contains("应用设置")
        let accountMenuOpen = route.contains("账号菜单")
        let hasBillingPage = containsAny(items, app == .doubao
            ? doubaoMain + doubaoDetail
            : workbuddyMain + workbuddyDetail)
        let stationRow = items.contains { canonical($0.text) == "平台奖励积分" }

        let sections = app == .doubao ? quotaSections : pointsSections
        let billingContext = alreadyInSettings || containsAny(items,main) ||
            route.contains(where:main.contains) || route.contains(where:detail.contains)
        if billingContext {
            // A generic "details" link is eligible only on a unique, adjacent
            // named quota or credits row. A plan or a renewal is never an anchor.
            let links = sections.compactMap { name in
                uniqueRowAction(in:items,anchor:name,labels:nearbyDetails)
            }
            if Set(links.map(\.key)).count > 1 { return nil }
            if let link = links.first, !route.contains(link.label) { return link }
        }
        if app == .workbuddy && stationRow {
            if let step = uniqueRowAction(in:items,anchor:"平台奖励积分",
                                          labels:["查看明细","明细","查看详情"]),
               route.contains("积分明细") || route.contains("平台奖励积分") || containsAny(items,["积分明细"]) {
                return step
            }
            if !route.contains("平台奖励积分") && (route.contains("积分明细") || containsAny(items,["积分明细"])) {
                return uniqueAction(in:items,labels:["平台奖励积分"])
            }
        }

        if containsAny(items, detail) || route.contains(where:detail.contains) ||
            (billingContext && containsAny(items,sections)) {
            // A single-word income tab only applies inside an identified statement.
            let tabs = items.filter { $0.text.count > 2 ||
                (["AXRadioButton","AXTab"].contains($0.role) && route.contains(where:detail.contains)) }
            if let step = uniqueAction(in:tabs,labels:incomeDetail), !route.contains(step.label) { return step }
        }
        if app == .doubao && !route.contains("活动赠送额度"),
           let step = uniqueAction(in:items,labels:["活动赠送额度","活动赠送额度明细"]) { return step }
        if billingContext,
           let step = uniqueAction(in:items,labels:detail.filter { !route.contains($0) }) { return step }
        if billingContext && !route.contains(where:detail.contains) {
            // Some clients show the details button as one combined accessible label.
            let combined = items.filter {
                !$0.activity && $0.press != nil && !isProhibited($0.text) &&
                    detailCaption(app:app, text:$0.text)
            }
            let keys = Set(combined.compactMap(\.press))
            if keys.count == 1, let key = keys.first {
                return StatementStep(key:key, label:app == .doubao ? "额度明细" : "积分明细")
            }
        }

        if billingContext {
            let categories = app == .doubao ? ["活动赠送","赠送额度","活动额度"] : ["奖励积分"]
            if let step = uniqueAction(in:items,labels:categories), !route.contains(step.label) { return step }
        }
        if app == .workbuddy,
           let credit = uniqueIdentifierAction(in: items, identifier: "user-menu-item--billing-credits",
                                               label: "查看积分余额") {
            return credit
        }

        if alreadyInSettings || hasBillingPage {
            if let step = uniqueAction(in: items, labels: main.filter { !route.contains($0) }) { return step }
            if containsAny(items, main), let step = uniqueAction(in: items, labels: detail) { return step }
            if containsAny(items, detail), let step = uniqueAction(in: items, labels: incomeDetail) { return step }
            return nil
        }

        if accountMenuOpen {
            if let step = uniqueAction(in: items, labels: main.filter { !route.contains($0) }) { return step }
            return uniqueAction(in: items, labels: settings, requireStatementMenu: true)
        }

        if route.isEmpty, let profile = uniqueProfileAction(app: app, items: items) {
            return profile
        }
        if route.isEmpty, let step = uniqueAction(in: items, labels: settings, requireStatementMenu: true) {
            return step
        }
        return nil
    }

    private static let allAllowedLabels = Set([doubaoMain,doubaoDetail,workbuddyMain,workbuddyDetail,
        incomeDetail,settings,quotaSections,pointsSections,nearbyDetails,["账号菜单","应用设置"]].flatMap { $0 })

    private static func canonical(_ text: String) -> String {
        let value = text.filter { !$0.isWhitespace && ![0x200B,0xFEFF,0x2060].contains($0.unicodeScalars.first?.value ?? 0) }
            .trimmingCharacters(in: CharacterSet(charactersIn: "›〉→>:：…»﹥❯〉❱"))
        // Accept an adjacent balance only as a navigation label, never a receipt.
        if let numeric = value.firstIndex(where:{ $0.isNumber }) {
            let prefix = String(value[..<numeric]).trimmingCharacters(in:CharacterSet(charactersIn:"(（:："))
            let suffix = String(value[numeric...])
            if (quotaSections.contains(prefix) || pointsSections.contains(prefix)) &&
                suffix.range(of:#"^[0-9][0-9,，.]{0,11}(?:/[0-9,，.]+)?(?:额度|积分|Credits)?[）)]?$"#,
                             options:.regularExpression) != nil { return prefix }
        }
        return value
    }

    private static func containsAny(_ items: [Item], _ labels: [String]) -> Bool {
        items.contains { !$0.activity && labels.contains(canonical($0.text)) }
    }

    private static func uniqueAction(in items: [Item], labels: [String],
                                     requireStatementMenu: Bool = false) -> StatementStep? {
        let exact = items.filter { item in
            !item.activity
                && labels.contains(canonical(item.text))
                && item.press != nil
                && !isProhibited(item.text)
                && (!requireStatementMenu || item.identifier == "statement-menu")
        }
        let byAction = Dictionary(grouping: exact, by: { $0.press! })

        // A nested label and its button can describe the same one action.
        // Collapse those only when their short accessibility paths intersect.
        let groups = Array(byAction.values)
        guard !groups.isEmpty else { return nil }
        var actionKeys = Set<Int>()
        for group in groups {
            guard let first = group.first else { continue }
            for other in group.dropFirst() {
                guard first.key == other.key || first.near(other, 2) else { return nil }
            }
            actionKeys.insert(first.press!)
        }
        guard actionKeys.count == 1, let key = actionKeys.first,
              let label = exact.first(where: { $0.press == key }).map({ canonical($0.text) }) else { return nil }
        return StatementStep(key: key, label: label)
    }

    private static func uniqueRowAction(in items: [Item], anchor: String,
                                        labels: [String]) -> StatementStep? {
        let anchors = items.filter { !$0.activity && canonical($0.text) == anchor }
        let candidates = items.filter { item in
            !item.activity && labels.contains(canonical(item.text)) && item.press != nil
                && !isProhibited(item.text)
                && anchors.contains { sameVisualRow($0, item) }
        }
        let keys = Set(candidates.compactMap(\.press))
        guard keys.count == 1, let key = keys.first,
              let label = candidates.first(where: { $0.press == key }).map({ canonical($0.text) }) else {
            return nil
        }
        return StatementStep(key: key, label: label)
    }

    private static func sameVisualRow(_ lhs: Item, _ rhs: Item) -> Bool {
        guard lhs.near(rhs, 4) || (lhs.trail.isEmpty && rhs.trail.isEmpty),
              let a = lhs.bounds, let b = rhs.bounds, a.height > 0, b.height > 0 else { return false }
        return abs(a.midY - b.midY) <= min(18, max(7, min(a.height, b.height) * 0.65))
    }

    private static func uniqueIdentifierAction(in items: [Item], identifier: String,
                                               label: String) -> StatementStep? {
        let matches = items.filter {
            !$0.activity && $0.identifier == identifier && $0.press != nil && !isProhibited($0.text)
        }
        let keys = Set(matches.compactMap(\.press))
        guard keys.count == 1, let key = keys.first else { return nil }
        return StatementStep(key: key, label: label)
    }

    private static func uniqueProfileAction(app: Target, items: [Item]) -> StatementStep? {
        let candidates = items.filter { item in
            guard !item.activity, item.press != nil, !isProhibited(item.text) else { return false }
            if item.identifier == "statement-menu" { return false }
            let isProfileIdentifier = Rules.profileIDs.contains(item.identifier) &&
                (app == .workbuddy || Rules.account.contains(canonical(item.text)))
            let isStatementProfile = item.identifier == "statement-profile"
                && app == .doubao && Rules.account.contains(canonical(item.text))
            let supportedRole = ["AXButton", "AXMenuButton", "AXPopUpButton"].contains(item.role)
                || (isStatementProfile && item.role == "AXStaticText")
            return (isProfileIdentifier || isStatementProfile) && supportedRole
        }
        let keys = Set(candidates.compactMap(\.press))
        guard keys.count == 1, let key = keys.first else { return nil }
        return StatementStep(key: key, label: "账号菜单")
    }

    private static func isProhibited(_ text: String) -> Bool {
        prohibited.contains(where: text.contains)
    }
}
