import Foundation

@main
struct StatementParserTests {
    static func main() {
        let day = "2030-06-15"
        let accepted: [(Target, String, Int, String?)] = [
            (.doubao, "2030-06-15每日签到奖励+200额度", 200, nil),
            (.doubao, "2030年6月15日18:04:12豆包工作每日签到已到账200额度", 200, "18:04:12"),
            (.doubao, "2030-06-15 21:35:01 每日签到奖励 +200额度", 200, "21:35:01"),
            (.doubao, "2030/6/15每日签到奖励到账200额度", 200, nil),
            (.doubao, "6月15日今日签到成功获得200额度", 200, nil),
            (.doubao, "今天每日签到+200", 200, nil),
            (.workbuddy, "2030-06-15Buddy加油站每日签到+100积分", 100, nil),
            (.workbuddy, "2030年6月15日Buddy加油站签到已入账100通用积分", 100, nil),
            (.workbuddy, "2030-06-15 09:40:00 Buddy加油站每日领取 +100积分", 100, "09:40:00"),
            (.workbuddy, "今天每日签到奖励+100Credits", 100, nil),
            (.workbuddy, "6月15日Buddy加油站每日领取+100", 100, nil)
        ]
        for (app, line, amount, time) in accepted {
            guard let receipt = StatementParser.receipt(app: app, day: day, line: line),
                  receipt.amount == amount, receipt.time == time else {
                fatalError("Expected accepted receipt for \(line)")
            }
        }

        let rejected: [(Target, String)] = [
            (.doubao, "2030-06-15每日签到+200Credits"),
            (.doubao, "2030-06-15每日签到+20天"),
            (.doubao, "2030-06-15每日签到+1,000额度"),
            (.doubao, "2030-06-15每日签到+10.5额度"),
            (.doubao, "2030-06-15每日签到+99额度待发放"),
            (.doubao, "2030-06-15每日签到可获得5额度"),
            (.doubao, "2030-06-15每日签到-5额度已入账"),
            (.workbuddy, "2030-06-15每日签到+9抽奖券"),
            (.workbuddy, "2030-06-15每日签到+100积分已撤回"),
            (.doubao, "2030-06-14每日签到奖励+200额度"),
            (.doubao, "2030年6月14日每日签到已到账200额度"),
            (.doubao, "没有日期每日签到+200额度"),
            (.doubao, "今日可领每日签到奖励+200额度"),
            (.doubao, "2030-06-15签到后余额200额度"),
            (.doubao, "2030-06-15累计每日签到奖励+200额度"),
            (.doubao, "2030-06-15连续签到大奖+200额度"),
            (.doubao, "2030-06-15活动赠送+200额度"),
            (.doubao, "2030-06-15每日签到消耗200额度"),
            (.doubao, "2030-06-15每日签到-200额度"),
            (.doubao, "2030-06-15每日签到+200积分"),
            (.doubao, "2030-06-15每日签到+200额度+50额度"),
            (.doubao, "2030-06-15每日签到奖励 +200额度 +50额度"),
            (.doubao, "2030-06-15 12-26每日签到+200额度"),
            (.doubao, "2030-06-15签到奖励+10元"),
            (.doubao, "2030-06-15每日签到奖励未成功+200额度"),
            (.workbuddy, "2030-06-14Buddy加油站每日签到+100积分"),
            (.workbuddy, "2030-06-15Buddy加油站今日可领100积分"),
            (.workbuddy, "2030-06-15Buddy加油站签到后余额100积分"),
            (.workbuddy, "2030-06-15Buddy加油站累计签到+100积分"),
            (.workbuddy, "2030-06-15Buddy加油站连续签到额外大奖+100积分"),
            (.workbuddy, "2030-06-15Buddy加油站每日签到消耗100积分"),
            (.workbuddy, "2030-06-15Buddy加油站每日签到-100积分"),
            (.workbuddy, "2030-06-15Buddy加油站每日签到+100额度"),
            (.workbuddy, "2030-06-15Buddy加油站签到奖励+100元"),
            (.workbuddy, "2030-06-15Buddy加油站签到奖励领取失败+100积分"),
            (.workbuddy, "2030-06-15邀请好友签到+100积分"),
            (.workbuddy, "2030-06-15Buddy加油站签到+100积分明天到期+20积分")
        ]
        for (app, line) in rejected {
            guard StatementParser.receipt(app: app, day: day, line: line) == nil else {
                fatalError("Expected rejection for \(line)")
            }
        }
        print("StatementParserTests passed (\(accepted.count + rejected.count) cases)")
    }
}
