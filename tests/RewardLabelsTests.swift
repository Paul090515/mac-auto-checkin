import Foundation

@main
struct RewardLabelsTests {
    private static var assertions = 0

    private static func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
        assertions += 1
        guard condition() else {
            fputs("FAIL: \(label)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        for text in ["签到", "立即签到", "每日签到", "今日签到", "签到领积分", "立即签到领额度",
                     "点击签到", "领取每日签到奖励", "Daily check-in", "Claim daily sign in"] {
            expect(RewardLabels.action(text), "recognize clear action \(text)")
        }
        for text in ["领取", "去领取", "领取奖励", "领取积分", "抽奖", "签到活动", "签到明细",
                     "签到成功后查看", "今日已签到", "每日签到活动已结束", "签到表", "签到领会员"] {
            expect(!RewardLabels.action(text), "reject unclear or non-action label \(text)")
        }

        for text in ["每日签到", "今日签到奖励", "今天签到", "每日签到任务", "本日签到", "当天签到奖励",
                     "Daily check-in", "Today's check-in", "daily sign in reward"] {
            expect(RewardLabels.daily(text), "recognize day-scoped description \(text)")
        }
        for text in ["签到", "签到奖励", "已签到", "连续签到第7天", "昨日签到", "上班签到", "会议签到",
                     "Daily meeting check-in", "签到活动已结束", "今日登录签到", "请阅读每日签到文档"] {
            expect(!RewardLabels.daily(text), "reject ambiguous description \(text)")
        }

        for text in ["每日签到奖励", "今日签到送积分", "签到领取50额度", "每日签到获得200积分",
                     "今天签到奖励100 Credits", "Daily check-in reward", "每日签到赠送额度",
                     "签到奖励积分", "每日签到领取100点数"] {
            expect(RewardLabels.reward(text), "recognize explicit reward \(text)")
        }
        for text in ["每日签到", "签到", "每日登录奖励", "今日可领200积分", "签到后余额200积分",
                     "每日签到付费奖励", "上班打卡奖励积分", "连续签到额外奖励100积分", "签到结果未知",
                     "每日签到+100会员天数", "签到扣除100积分"] {
            expect(!RewardLabels.reward(text), "reject unsupported reward wording \(text)")
        }

        for text in ["已签到", "今日已签到", "今日签到成功", "每日签到已完成", "今日已领取",
                     "签到成功，获得100积分", "Already checked in today", "Daily check-in complete",
                     "Daily check in claimed"] {
            expect(RewardLabels.complete(text), "recognize completion \(text)")
        }
        for text in ["签到", "签到奖励", "每日签到可领取", "昨日已签到", "每日签到活动已结束",
                     "上班已签到", "Daily meeting check-in complete", "今日签到未完成",
                     "签到未成功", "Daily check-in incomplete"] {
            expect(!RewardLabels.complete(text), "reject non-current completion \(text)")
        }

        for text in ["上班打卡", "下班打卡", "每日考勤签到", "会议签到", "位置签到", "签到表",
                     "购买每日签到奖励", "签到后立即充值", "补签", "邀请好友签到", "每日签到抽奖",
                     "签到授权", "登录后签到", "安全验证", "开通订阅后签到", "分享签到",
                     "签署每日签到承诺", "同意条款并签到", "连续签到大奖", "连续签到额外奖励",
                     "每日签到消耗10积分", "每日签到支付10元", "面签签到", "非免费打卡", "广告签到",
                     "Attendance check-in", "Location check-in", "Claim streak bonus"] {
            expect(RewardLabels.unsafe(text), "flag unsafe or unrelated flow \(text)")
            expect(!RewardLabels.action(text), "never accept unsafe action \(text)")
            expect(!RewardLabels.daily(text), "never accept unsafe daily context \(text)")
            expect(!RewardLabels.reward(text), "never accept unsafe reward \(text)")
            expect(!RewardLabels.complete(text), "never accept unsafe completion \(text)")
        }

        expect(RewardLabels.action("每日簽到"), "normalize traditional Chinese action")
        expect(RewardLabels.daily("今日簽到獎勵"), "normalize traditional Chinese daily label")
        expect(RewardLabels.reward("今日簽到贈送積分"), "normalize traditional Chinese reward")
        expect(RewardLabels.complete("今日已簽到"), "normalize traditional Chinese completion")
        expect(RewardLabels.action("  Daily  Check-in  "), "normalize compact English spacing")
        expect(!RewardLabels.action("please check in to work"), "reject free-form English prose")

        print("RewardLabelsTests passed (\(assertions) assertions)")
    }
}
