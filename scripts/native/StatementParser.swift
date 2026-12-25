import Foundation

struct StatementReceipt: Equatable {
    let amount: Int
    let time: String?
}

enum StatementParser {
    private static let blockers = [
        "可领", "待领", "预计", "预告", "累计", "余额", "剩余", "消耗", "扣除", "扣减", "支出",
        "消费", "支付", "充值", "购买", "兑换", "过期", "失效", "有效期", "连续签到", "连签",
        "大奖", "邀请", "任务奖励", "周年", "明日", "明天", "昨日", "昨天", "补签", "未到账", "待到账",
        "未获得", "未成功", "消费明细", "消耗明细", "失败", "未领取", "待发放", "待入账", "已撤回", "撤销", "退回", "可获得",
        "可获", "最多", "上限", "有机会", "预计", "翻倍", "抽奖", "待处理", "未入账", "未发放",
        "元", "金币", "token", "现金", "天数", "未签到", "未签", "将于", "将获得", "将发放", "预期"
    ]

    static func isDisqualifier(_ text: String) -> Bool {
        blockers.contains(where:text.localizedCaseInsensitiveContains)
    }

    static func receipt(app: Target, day: String, line: String) -> StatementReceipt? {
        guard day.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil,
              line.count <= 220 else { return nil }
        let normalized = line.filter { !$0.isWhitespace }.replacingOccurrences(of: "＋", with: "+")
        guard !normalized.isEmpty,
              !isDisqualifier(normalized) else { return nil }
        guard !(app == .doubao && (normalized.contains("积分") || normalized.localizedCaseInsensitiveContains("credit"))),
              !(app == .workbuddy && normalized.contains("额度")) else { return nil }

        let parts = day.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let date = Int(parts[2]) else { return nil }
        let datePattern = #"(?<![0-9])(?:([0-9]{4})[-/.年])?([0-9]{1,2})[-/.月]([0-9]{1,2})日?(?=(?:[01][0-9]|2[0-3]):[0-5][0-9]|[^0-9]|$)"#
        guard let dateRegex = try? NSRegularExpression(pattern: datePattern) else { return nil }
        let wholeRange = NSRange(normalized.startIndex..., in: normalized)
        let matches = dateRegex.matches(in: normalized, range: wholeRange)
        let todayWord = normalized.contains("今天") || normalized.contains("今日")
        guard matches.count <= 1, !matches.isEmpty || todayWord else { return nil }
        for match in matches {
            guard let monthRange = Range(match.range(at: 2), in: normalized),
                  let dayRange = Range(match.range(at: 3), in: normalized),
                  let foundMonth = Int(normalized[monthRange]), let foundDate = Int(normalized[dayRange]) else { return nil }
            let foundYear: Int
            if match.range(at: 1).location != NSNotFound,
               let yearRange = Range(match.range(at: 1), in: normalized), let parsedYear = Int(normalized[yearRange]) {
                foundYear = parsedYear
            } else {
                foundYear = year
            }
            guard foundYear == year, foundMonth == month, foundDate == date else { return nil }
        }
        // Mixing different relative days cannot prove one transaction.
        let relativeDays = ["今天", "今日", "昨日", "昨天", "明日", "明天"]
        if relativeDays.filter(normalized.contains).count > 1 { return nil }

        let daily = ["每日签到","今日签到","签到奖励","签到成功","签到入账","签到赠送"].contains(where:normalized.contains)
            || normalized.split(separator:"|").contains("签到")
        let buddy = app == .workbuddy && normalized.contains("Buddy加油站") &&
            (normalized.contains("每日领取") || normalized.contains("签到"))
        guard daily || buddy else { return nil }

        let timePattern = #"(?<![0-9])([01][0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9])?(?![0-9])"#
        guard let timeRegex = try? NSRegularExpression(pattern: timePattern) else { return nil }
        var withoutDates = normalized
        for match in matches.reversed() {
            if let range = Range(match.range, in: withoutDates) { withoutDates.replaceSubrange(range, with: " ") }
        }
        // Recompute ranges after removing dates. NSRange offsets from the original
        // string cannot be reused after its contents change.
        let withoutDatesRange = NSRange(withoutDates.startIndex..., in: withoutDates)
        let timeMatches = timeRegex.matches(in: withoutDates, range: withoutDatesRange)
        guard timeMatches.count <= 1 else { return nil }
        let time: String?
        if let match = timeMatches.first, let range = Range(match.range, in: withoutDates) {
            time = String(withoutDates[range])
        } else {
            time = nil
        }

        var stripped = withoutDates
        for match in timeMatches.reversed() {
            if let range = Range(match.range, in: stripped) { stripped.replaceSubrange(range, with: " ") }
        }

        guard stripped.range(of: #"[-−﹣－][0-9]|[0-9][.,，][0-9]|[0-9](?:天|次|倍|%|％|张|小时|分钟|美元|枚|分/)"#,
                             options:.regularExpression) == nil else { return nil }
        let unit = app == .doubao ? #"(?:个)?(?:活动赠送|豆包工作)?额度"# : #"(?:通用积分|积分|Credits)"#
        let explicitPositive = #"(?:[+]|(?:已)?(?:到账|入账|获得|领取|发放|赠送)[+]?)([1-9][0-9]{0,7})(?:"# + unit + #")?"#
        let trailingUnit = #"([1-9][0-9]{0,7})(?:"# + unit + #")(?:已)?(?:到账|入账|获得|领取|发放|赠送)"#
        guard let positiveRegex = try? NSRegularExpression(pattern: explicitPositive, options: .caseInsensitive),
              let trailingRegex = try? NSRegularExpression(pattern: trailingUnit, options: .caseInsensitive) else { return nil }
        let strippedRange = NSRange(stripped.startIndex..., in: stripped)
        let positiveMatches = positiveRegex.matches(in: stripped, range: strippedRange)
        let trailingMatches = trailingRegex.matches(in: stripped, range: strippedRange)
        guard positiveMatches.count + trailingMatches.count == 1 else { return nil }
        let selected = positiveMatches.first ?? trailingMatches.first!
        guard let amountRange = Range(selected.range(at: 1), in: stripped),
              let amount = Int(stripped[amountRange]), amount > 0 else { return nil }

        // Any unexplained number in the row could represent a different reward, balance,
        // date or streak. Keep the parser conservative and require one amount only.
        let withoutAmount = stripped.replacingCharacters(in: amountRange, with: " ")
        if withoutAmount.range(of: #"[0-9]"#, options: .regularExpression) != nil { return nil }

        // A bare positive number is permitted in an already verified statement column.
        // A trailing, unknown unit must never be silently discarded.
        let suffix = String(stripped[amountRange.upperBound...])
        if !suffix.isEmpty && suffix.range(of: #"^(?:[ ,，。!！|·]|"# + unit +
            #"|已到账|已入账|已发放|到账|入账|获得|领取|发放|赠送|每日签到|签到奖励|Buddy加油站|今天|今日)"#,
            options:[.regularExpression,.caseInsensitive]) == nil { return nil }
        return StatementReceipt(amount: amount, time: time)
    }
}
