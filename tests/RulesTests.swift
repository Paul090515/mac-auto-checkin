import Foundation

@main
struct RulesTests {
    private static var assertions = 0

    private static func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
        assertions += 1
        guard condition() else {
            fputs("FAIL: \(label)\n", stderr)
            exit(1)
        }
    }

    private static func item(_ key: Int, _ text: String, role: String = "AXStaticText",
                             trail: [Int] = [], press: Int? = nil,
                             activity: Bool = true, checked: Bool = false) -> Item {
        Item(key, text, role: role, trail: trail, press: press, activity: activity, checked: checked)
    }

    private static func activityItems(_ extra: [Item] = []) -> [Item] {
        [
            item(10, "每日签到", trail: [1, 2]),
            item(11, "签到", role: "AXButton", trail: [1, 2], press: 101)
        ] + extra
    }

    static func main() {
        expect(Target.match("com.bot.pc.doubao", "/Applications/Doubao.app") == .doubao,
               "Doubao bundle and path")
        expect(Target.match("com.tencent.workbuddy.mac", "/Applications/WorkBuddy.app") == .workbuddy,
               "WorkBuddy bundle and path")
        unsetenv("MAC_CHECKIN_DOUBAO_NAME")
        expect(!Rules.doubaoAccountConfigured, "missing local account setting is visible")
        let missing = Rules(app:.doubao,items:[item(90,"Local Test Account",activity:false)])
        expect(missing.choose() == .stop("缺少本机确认的豆包账号显示名"),
               "never match a hardcoded local account")
        let invalid = String(repeating: "x", count: 81)
        setenv("MAC_CHECKIN_DOUBAO_NAME", invalid, 1)
        expect(!Rules.doubaoAccountConfigured,"reject an overlong account display name")
        setenv("MAC_CHECKIN_DOUBAO_NAME", "  Local Test Account  ", 1)
        expect(Rules.doubaoAccountConfigured,"accept a configured local display name")
        let partialAccount = Rules(app:.doubao,items:activityItems() + [
            item(90,"Local Test Account Extra",activity:false)
        ])
        expect(partialAccount.choose() == .stop("未确认豆包账号"),
               "only match the exact configured account display name")
        expect(Target.match("com.bot.pc.doubao", "/Applications/WorkBuddy.app") == nil,
               "reject mixed Doubao identity and path")
        expect(Target.match("com.tencent.workbuddy.mac", "/Applications/Other.app") == nil,
               "reject a nonofficial app path")
        expect(Target.match("com.example.doubao", "/Applications/Doubao.app") == nil,
               "reject an unrecognized bundle identifier")

        expect(Rules.activityURL("https://www.doubao.com/pc/agent-explore"),
               "accept official activity URL")
        expect(!Rules.activityURL("https://doubao.com.evil.test/pc/agent-explore"),
               "reject an impostor host")
        expect(!Rules.activityURL("http://www.doubao.com/pc/agent-explore"),
               "reject an insecure URL")
        expect(!Rules.activityURL("https://www.doubao.com/pc/other"),
               "reject a different page")

        let ready = Rules(app: .doubao, items: activityItems() + [item(90, "Local Test Account", activity: false)])
        expect(ready.choose() == .claim(101), "choose the unique daily sign-in button")
        let promotion = item(20, "立即领取", role: "AXButton", trail: [3, 2],
                             press: 202, activity: true)
        expect(Rules(app: .doubao,
                     items: activityItems([promotion]) + [item(90, "Local Test Account", activity: false)])
                    .choose() == .claim(101),
               "ignore a promotion button outside the daily sign-in row")
        let twoClaims = activityItems() + [
            item(12, "立即领取", role: "AXButton", trail: [1, 2], press: 102)
        ] + [item(90, "Local Test Account", activity: false)]
        expect(Rules(app: .doubao, items: twoClaims).choose()
                    == .stop("没有唯一可用的签到按钮"),
               "stop when the daily row has multiple claim controls")

        let signed = Rules(app: .doubao, items: [
            item(10, "每日签到", trail: [1, 2]),
            item(11, "已签到", trail: [1, 2])
        ] + [item(90, "Local Test Account", activity: false)])
        expect(signed.choose() == .done(nil), "skip an already-signed daily row")

        let workbuddyReady = Rules(app: .workbuddy, items: [
            item(9, "个人版"), item(10, "Buddy加油站", trail: [1, 2]),
            item(11, "今日可领100积分", trail: [1, 2]),
            item(12, "领取积分", role: "AXButton", trail: [1, 2], press: 120)
        ])
        expect(workbuddyReady.choose() == .claim(120),
               "choose the daily WorkBuddy claim row")
        let workbuddySigned = Rules(app: .workbuddy, items: [
            item(9, "个人版"), item(10, "Buddy加油站", trail: [1, 2]),
            item(11, "今日可领100积分", trail: [1, 2]),
            item(12, "今日已领取", trail: [1, 2])
        ])
        expect(workbuddySigned.choose() == .done(nil),
               "skip an already-claimed WorkBuddy row")

        let captcha = Rules(app: .doubao, items: activityItems() + [
            item(30, "请完成验证", activity: false),
            item(90, "Local Test Account", activity: false)
        ])
        expect(captcha.choose() == .stop("登录、验证或资格需要确认"),
               "stop on a verification prompt")
        let unknownPage = Rules(app: .doubao, items: [
            item(90, "Local Test Account", activity: false),
            item(12, "其他活动", role: "AXButton", press: 112, activity: false)
        ])
        expect(unknownPage.choose() == .stop("未识别唯一活动入口"),
               "stop when the page has no recognized activity entry")

        let success = Rules(app: .workbuddy, items: [])
        expect(success.value(item(40, "签到成功，获得100积分", activity: true)) == 100,
               "read the credited amount from an explicit success message")
        expect(success.value(item(41, "今日可领100积分", activity: true)) == nil,
               "do not mistake an advertised claim amount for a credit")

        let toast = Item(71,"领取成功！获得 86 Credits",notice:true)
        let signedWithToast = Rules(app:.workbuddy,items:workbuddySigned.items + [toast])
        expect(signedWithToast.choose(submitted:true) == .done(86), "match a new official success toast after claim")
        expect(signedWithToast.choose() == .done(nil), "ignore old notification on a later opening")
        expect(Rules(app:.workbuddy,items:workbuddyReady.items+[toast]).choose() != .claim(120),
               "no submission with an old success toast present")
        expect(Rules(app:.workbuddy,items:workbuddySigned.items+[Item(71,"领取成功！获得86Credits")])
            .choose(submitted:true) == .done(nil), "ignore unrelated receipt text")
        print("RulesTests passed (\(assertions) assertions)")
    }
}
