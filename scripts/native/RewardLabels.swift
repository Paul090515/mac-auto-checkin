import Foundation

/// Conservative wording checks for discovering daily reward check-ins.
/// These helpers classify visible text only and never perform an action.
enum RewardLabels {
    private static let unsafeTerms = [
        "上班", "下班", "打卡", "签到地点", "签到位置", "定位", "签到会议", "消費", "扣款",
        "抵扣", "消耗", "转账", "汇款", "扣费", "扣取", "费用", "会员专享", "付钱", "观看广告", "看广告",
        "签到报名", "报名", "实名", "人脸", "自动续", "同意协议", "购买", "注销", "确认订单",
        "password", "payment", "check out", "clock out", "geolocation", "school attendance", "advertisement", "pay now", "考勤", "打卡考勤", "会议签到", "会议预约", "会议室",
        "位置签到", "定位签到", "签到表", "签名表", "补签", "补卡", "迟到", "早退",
        "请假", "加班", "工时", "培训签到", "课程签到", "活动报名签到", "现场签到",
        "购买", "充值", "付费", "支付", "续费", "开通", "订阅", "升级", "兑换",
        "邀请", "抽奖", "授权", "登录", "驗證", "验证", "验证码", "身份认证", "安全校验",
        "分享", "签署", "签约", "同意", "条款", "连续签到大奖", "连续签到额外奖励",
        "连签大奖", "连签额外奖励", "连续签到奖励", "签到连续奖励", "活动已结束", "已过期",
        "消耗", "扣除", "扣减", "支付", "花费", "面签", "非免费打卡", "广告任务", "广告签到",
        "未完成", "未成功", "未领取", "没有完成", "没有成功", "not completed", "incomplete",
        "unsuccessful", "not claimed",
        "attendance", "clock in", "clock-in", "meeting", "location check-in", "makeup check-in",
        "make up check-in", "recharge", "purchase", "subscribe", "subscription", "upgrade",
        "payment", "invite", "lottery", "authorization", "verification", "sign contract",
        "share", "terms and conditions", "streak bonus", "consecutive check-in bonus"
    ]

    private static let actionLabels: Set<String> = [
        "签到", "每日签到", "今日签到", "现在签到", "立即签到", "马上签到", "开始签到",
        "点击签到", "签到领积分", "签到领额度", "签到领奖励", "签到领取奖励", "签到领取积分",
        "每日签到领积分", "每日签到领额度", "每日签到领奖励", "立即签到领积分", "立即签到领额度",
        "立即签到领奖励", "领取每日签到奖励", "领取每日签到积分", "领取每日签到额度",
        "daily check-in", "daily check in", "check in daily", "daily sign-in", "daily sign in",
        "check-in", "check in", "claim daily check-in", "claim daily check in",
        "claim daily sign-in", "claim daily sign in"
    ]

    private static let completionLabels: Set<String> = [
        "已签到", "今日已签到", "今天已签到", "每日已签到", "签到成功", "今日签到成功", "每日签到成功",
        "签到已完成", "每日签到已完成", "今日签到已完成", "今日已领取", "今天已领取", "今日已领",
        "今日礼包已到账", "daily check-in complete", "daily check in complete", "checked in today",
        "already checked in today", "daily check-in claimed", "daily check in claimed", "check-in successful"
    ]

    private static let dailyLabels: Set<String> = [
        "每日签到", "每日签到奖励", "每日签到任务", "每日签到活动", "每日签到领积分", "每日签到领额度",
        "每日签到领奖励", "今日签到", "今日签到奖励", "今日签到任务", "今日签到领积分",
        "今日签到领额度", "今日签到领奖励", "今天签到", "今天签到奖励", "本日签到", "当天签到", "当天签到奖励",
        "daily check-in", "daily check in", "daily check-in reward", "daily check in reward",
        "daily sign-in", "daily sign in", "today's check-in", "today check-in"
    ]

    private static let rewardLabels: Set<String> = [
        "签到奖励", "每日签到奖励", "今日签到奖励", "签到领积分", "签到领额度", "签到送积分", "签到送额度",
        "签到奖励积分", "签到奖励额度", "签到领取积分", "签到领取额度", "签到领取奖励", "签到领奖励",
        "每日签到送积分", "每日签到送额度", "每日签到领积分", "每日签到领额度",
        "今日签到送积分", "今日签到送额度", "今日签到领积分", "今日签到领额度",
        "积分签到奖励", "额度签到奖励", "check-in reward", "check in reward", "daily check-in reward",
        "daily check in reward", "check-in credits", "check-in points", "daily check-in points",
        "daily check-in credits"
    ]

    private static let normalizedUnsafeTerms = unsafeTerms.map(normalize)
    private static let normalizedActionLabels = Set(actionLabels.map(normalize))
    private static let normalizedCompletionLabels = Set(completionLabels.map(normalize))
    private static let normalizedDailyLabels = Set(dailyLabels.map(normalize))
    private static let normalizedRewardLabels = Set(rewardLabels.map(normalize))

    /// Rejects text associated with attendance, payments, account checks or unrelated campaigns.
    static func unsafe(_ text: String) -> Bool {
        let value = normalize(text)
        guard !value.isEmpty else { return false }
        return normalizedUnsafeTerms.contains { value.contains($0) }
    }

    /// True only for short, recognizable daily check-in controls.
    static func action(_ text: String) -> Bool {
        let value = normalize(text)
        guard !value.isEmpty, value.count <= 42, !unsafe(text) else { return false }
        if normalizedActionLabels.contains(value) { return true }
        let known = ["立即", "马上", "现在", "今日", "今天", "每日", "免费", "开始", "点击"]
        let suffixes = ["签到", "签到领积分", "签到领额度", "签到领奖励", "签到领取奖励", "签到领取积分"]
        return known.contains { prefix in suffixes.contains { value == prefix + $0 } }
    }

    /// Identifies short descriptions explicitly tied to today's or a daily check-in.
    static func daily(_ text: String) -> Bool {
        let value = normalize(text)
        guard !value.isEmpty, value.count <= 64, !unsafe(text) else { return false }
        if normalizedDailyLabels.contains(value) { return true }
        if value.range(of:#"^(?:每日|今日|今天|当天|本日)(?:免费)?签到(?:奖励|获得|发放|赠送|领取|送|领)?[0-9]{0,7} *(?:积分|额度|点数|credits|points)?$"#,options:.regularExpression) != nil { return true }
        return value.range(of: #"^(?:daily|today) (?:check in|sign in)(?: reward| task)?$"#,
                           options: .regularExpression) != nil
    }

    /// Requires a clearly stated reward and a daily-check-in context.
    static func reward(_ text: String) -> Bool {
        let value = normalize(text)
        guard !value.isEmpty, value.count <= 72, !unsafe(text) else { return false }
        if normalizedRewardLabels.contains(value) { return true }
        let positive = #"^(?:(?:每日|今日|今天|当天|本日)?签到(?:奖励|获得|发放|赠送|领取|送|领)[0-9]*\s*(?:积分|额度|点数|credits|points)|(?:daily|today) (?:check in|sign in) (?:reward|earn|get|receive) [0-9]* (?:credits|points))$"#
        return value.range(of: positive, options: .regularExpression) != nil
    }

    /// Identifies explicit completion wording for today's daily check-in.
    static func complete(_ text: String) -> Bool {
        let value = normalize(text)
        guard !value.isEmpty, value.count <= 64, !unsafe(text) else { return false }
        if normalizedCompletionLabels.contains(value) { return true }
        let chinese = #"^(?:今日|今天|每日)?签到(?:成功|已完成|已领取|已领)(?:\s*获得[0-9]+(?:积分|额度|点数))?$"#
        let english = #"^(?:today|daily) (?:check in|sign in) (?:complete|completed|claimed|successful)$"#
        return value.range(of: chinese, options: .regularExpression) != nil
            || value.range(of: english, options: .regularExpression) != nil
    }

    // Separate positive point values are evidence only when paired with an
    // explicit daily check-in on the same panel. Never use them as a receipt.
    static func pointsLabel(_ text: String) -> Bool {
        text.range(of:#"^\s*[+＋]\s*[1-9][0-9]{0,6}\s*(?:积分|積分|额度|額度|点数|points|credits)\s*$"#,
                   options:[.regularExpression,.caseInsensitive]) != nil
    }

    private static func normalize(_ text: String) -> String {
        let transform = StringTransform(rawValue: "Traditional-Simplified")
        let traditional = text.unicodeScalars.contains(where:{ (0x4E00...0x9FFF).contains($0.value) })
            ? (text.applyingTransform(transform, reverse:false) ?? text) : text
        let folded = traditional.folding(options: String.CompareOptions([.caseInsensitive, .diacriticInsensitive]),
                                         locale: Locale(identifier: "en_US_POSIX"))
        let filtered = folded.lowercased().unicodeScalars.map { scalar -> String in
            CharacterSet.alphanumerics.contains(scalar) || (0x4E00...0x9FFF).contains(scalar.value)
                ? String(scalar) : " "
        }.joined()
        return filtered.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
