import Foundation

@main
struct StatementNavigationTests {
    private static var assertions = 0

    private static func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
        assertions += 1
        guard condition() else {
            fputs("FAIL \(label)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        setenv("MAC_CHECKIN_DOUBAO_NAME", "Local Test Account", 1)
        let doubaoProfile = Item(1, "Local Test Account", role:"AXButton", identifier:"user-avatar", press:1)
        expect(StatementNavigation.next(app:.doubao,items:[doubaoProfile],route:[])
               == StatementStep(key:1,label:"账号菜单"), "open only the verified Doubao account menu")

        let buddyProfile = Item(2, "", role:"AXButton", identifier:"user-menu-trigger--workbuddy", press:2)
        expect(StatementNavigation.next(app:.workbuddy,items:[buddyProfile],route:[])
               == StatementStep(key:2,label:"账号菜单"), "open WorkBuddy through its exact profile identifier")
        expect(StatementNavigation.next(app:.workbuddy,
            items:[Item(3,"打开头像",role:"AXButton",identifier:"avatar-image",press:3)],route:[]) == nil,
            "do not guess a WorkBuddy account control")
        let statementProfile = Item(35,"Local Test Account",role:"AXStaticText",identifier:"statement-profile",press:35)
        expect(StatementNavigation.next(app:.doubao,items:[statementProfile],route:[])
               == StatementStep(key:35,label:"账号菜单"),
               "accept the marked configured account name on the profile button")

        let accountMenu = [
            Item(4,"账号管理",role:"AXButton",press:4),
            Item(5,"订阅与额度管理",role:"AXButton",identifier:"statement-menu",press:5),
            Item(6,"设置",role:"AXButton",identifier:"statement-menu",press:6)
        ]
        expect(StatementNavigation.next(app:.doubao,items:accountMenu,route:["账号菜单"])
               == StatementStep(key:5,label:"订阅与额度管理"),
               "take the explicit Doubao quota destination before settings")
        let duplicateSettings = [
            Item(7,"设置",role:"AXButton",identifier:"statement-menu",press:7),
            Item(8,"设置",role:"AXButton",identifier:"statement-menu",press:8)
        ]
        expect(StatementNavigation.next(app:.doubao,items:duplicateSettings,route:["账号菜单"]) == nil,
               "stop on ambiguous settings items")
        let oneMenuSetting = [
            Item(9,"设置",role:"AXStaticText",press:10),
            Item(10,"设置",role:"AXButton",identifier:"statement-menu",press:10)
        ]
        expect(StatementNavigation.next(app:.doubao,items:oneMenuSetting,route:["账号菜单"])
               == StatementStep(key:10,label:"设置"),
               "accept one nested settings label under the statement menu")
        expect(StatementNavigation.next(app:.doubao,
            items:[Item(11,"设置",role:"AXButton",press:11)],route:["账号菜单"]) == nil,
            "require a menu-scoped settings button")

        let doubaoSettings = [
            Item(12,"订阅与额度管理",role:"AXButton",press:12),
            Item(13,"立即领取",role:"AXButton",press:13)
        ]
        expect(StatementNavigation.next(app:.doubao,items:doubaoSettings,route:["应用设置"])
               == StatementStep(key:12,label:"订阅与额度管理"),
               "navigate to Doubao quota administration")
        let doubaoCreditPage = [
            Item(14,"额度管理"),
            Item(15,"额度明细",role:"AXButton",press:15)
        ]
        expect(StatementNavigation.next(app:.doubao,items:doubaoCreditPage,
                                        route:["应用设置","额度管理"])
               == StatementStep(key:15,label:"额度明细"),
               "navigate from quota administration to quota detail")
        let doubaoGiftPage = [
            Item(36,"活动赠送额度"), Item(37,"获取明细",role:"AXButton",press:37)
        ]
        expect(StatementNavigation.next(app:.doubao,items:doubaoGiftPage,
                                        route:["应用设置","额度管理","额度明细"])
               == StatementStep(key:37,label:"获取明细"),
               "open gift quota receipt details before a dated row is present")
        expect(StatementNavigation.isStatement(app:.doubao,
            items:[Item(16,"额度明细"),Item(17,"活动赠送额度"),Item(18,"暂无记录")],
            route:["应用设置","额度管理","额度明细","活动赠送额度"]),
               "recognize the actual Doubao gift quota detail page")
        expect(!StatementNavigation.isStatement(app:.doubao,
            items:[Item(19,"余额"),Item(20,"可用额度"),Item(21,"活动赠送额度")],route:[]),
               "a quota balance page alone is not a statement")

        let buddyCredits = [
            Item(22,"查看积分余额",role:"AXButton",identifier:"user-menu-item--billing-credits",press:22)
        ]
        expect(StatementNavigation.next(app:.workbuddy,items:buddyCredits,route:[])
               == StatementStep(key:22,label:"查看积分余额"),
               "use the official WorkBuddy credit page link")
        let buddySettings = [Item(23,"套餐与积分",role:"AXButton",press:23)]
        expect(StatementNavigation.next(app:.workbuddy,items:buddySettings,route:["应用设置"])
               == StatementStep(key:23,label:"套餐与积分"),
               "find WorkBuddy plan and points under app settings")
        let buddyBreakdown = [
            Item(24,"积分明细",role:"AXHeading"),
            Item(25,"平台奖励积分",role:"AXButton",press:25)
        ]
        expect(StatementNavigation.next(app:.workbuddy,items:buddyBreakdown,
                                        route:["应用设置","套餐与积分"])
               == StatementStep(key:25,label:"平台奖励积分"),
               "inspect platform reward points")
        let platformDetail = [
            Item(26,"平台奖励积分",bounds:CGRect(x:30,y:200,width:150,height:24)),
            Item(27,"查看明细",role:"AXButton",press:27,bounds:CGRect(x:450,y:200,width:80,height:24))
        ]
        expect(!StatementNavigation.isStatement(app:.workbuddy,items:platformDetail,
                                                route:["查看积分余额","积分明细"]),
               "allow the platform reward detail row to be opened")
        expect(StatementNavigation.next(app:.workbuddy,items:platformDetail,
                                        route:["查看积分余额","积分明细"])
               == StatementStep(key:27,label:"查看明细"),
               "open the detail button on the same platform reward row")
        let ambiguousPlatformDetail = platformDetail + [
            Item(28,"查看明细",role:"AXButton",press:28,bounds:CGRect(x:600,y:200,width:80,height:24))
        ]
        expect(StatementNavigation.next(app:.workbuddy,items:ambiguousPlatformDetail,
                                        route:["查看积分余额","积分明细"]) == nil,
               "stop on multiple buttons in the platform reward row")
        let unrelatedDetail = [
            Item(38,"平台奖励积分",bounds:CGRect(x:30,y:200,width:150,height:24)),
            Item(39,"查看明细",role:"AXButton",press:39,bounds:CGRect(x:450,y:260,width:80,height:24))
        ]
        expect(StatementNavigation.next(app:.workbuddy,items:unrelatedDetail,
                                        route:["查看积分余额","积分明细"]) == nil,
               "do not open a detail button from another row")
        expect(StatementNavigation.isStatement(app:.workbuddy,
            items:[Item(29,"积分明细"),Item(30,"平台奖励积分"),Item(31,"2030-06-15")],
            route:["查看积分余额","积分明细","平台奖励积分"]),
               "recognize an opened WorkBuddy points statement")
        expect(!StatementNavigation.isStatement(app:.workbuddy,
            items:[Item(32,"积分明细"),Item(33,"套餐基础积分"),Item(34,"余额")],route:[]),
               "do not classify package balance breakdown as today's reward statement")

        for target in [Target.doubao, .workbuddy] {
            let unsafeLabels = ["立即领取", "购买积分", "开通套餐", "升级", "兑换", "邀请好友", "账号管理", "更换账号"]
            for (offset, label) in unsafeLabels.enumerated() {
                let item = Item(100 + offset,label,role:"AXButton",press:100 + offset)
                expect(StatementNavigation.next(app:target,items:[item],route:[]) == nil,
                       "reject unsafe entry \(label)")
            }
        }

        expect(StatementNavigation.blocked([Item(40,"请完成安全验证")]),
               "stop at verification prompt")
        expect(StatementNavigation.blocked([Item(41,"企业版")]),
               "stop for enterprise account")
        expect(!StatementNavigation.relevant("每日签到可领200额度"),
               "ignore the daily claim page")
        expect(StatementNavigation.relevant("每日签到奖励"), "keep the check-in source row")
        expect(StatementNavigation.relevant("2030-06-15"), "keep a receipt date")
        expect(StatementNavigation.relevant("+200额度"), "keep an amount in a separate cell")
        expect(StatementNavigation.relevant("积分明细"), "retain statement navigation label")

        expect(StatementNavigation.relevant("2030-06-15 21:05"), "accept a timestamp in a separate cell")
        expect(!StatementNavigation.isStatement(app:.doubao,
            items:[Item(80,"2030-06-15每日签到+250额度")],route:[]), "reject an unscoped dated sentence")
        expect(!StatementNavigation.isStatement(app:.workbuddy,
            items:[Item(80,"今天每日签到+100积分")],route:["应用设置"]), "reject a non-statement date and amount")
        expect(StatementNavigation.next(app:.workbuddy,items:[
            Item(1,"平台奖励积分",trail:[41],bounds:CGRect(x:0,y:0,width:20,height:20)),
            Item(2,"查看明细",role:"AXButton",trail:[55],press:2,bounds:CGRect(x:60,y:0,width:20,height:20))],
            route:["积分明细"]) == nil, "unrelated panels on the same baseline")
        let gifted = Item(11,"活动赠送额度（888）",trail:[10],bounds:CGRect(x:30,y:100,width:120,height:26))
        let details = Item(12,"查看明细",role:"AXButton",trail:[10],press:12,bounds:CGRect(x:170,y:100,width:80,height:24))
        expect(StatementNavigation.next(app:.doubao,items:[gifted,details],route:["订阅与额度管理"]) ==
            StatementStep(key:12,label:"查看明细"), "receipt navigation with a balance label")
        expect(StatementNavigation.displayCategory("活动赠送额度（888）") == "活动赠送额度",
               "never put a balance in a navigation label")
        expect(StatementNavigation.next(app:.doubao,items:[Item(8,"套餐续费",trail:[10]),details],
               route:["订阅与额度管理"]) == nil, "no generic details for a subscription")
        expect(StatementNavigation.next(app:.workbuddy,items:[Item(11,"剩余积分:88",trail:[10],
             bounds:CGRect(x:30,y:100,width:120,height:26)),details],route:["套餐与积分"]) ==
             StatementStep(key:12,label:"查看明细"), "credits with a visible balance")
        for text in ["额度使用明细","活动赠送额度查看明细","查看额度收支记录","赠送额度（600）查看明细"] {
            expect(StatementNavigation.next(app:.doubao,items:[Item(12,text,role:"AXButton",press:12)],
                   route:["订阅与额度管理"])?.key == 12, "qualified quota detail caption")
        }
        for text in ["领取额度后查看明细","套餐购买明细","点击升级套餐查看明细","可领额度记录","获得","详情"] {
            expect(StatementNavigation.next(app:.doubao,items:[Item(13,text,role:"AXButton",press:13)],
                   route:["订阅与额度管理"]) == nil, "no promotion or unrelated detail caption")
        }
        print("StatementNavigationTests passed (\(assertions) assertions)")
    }
}
