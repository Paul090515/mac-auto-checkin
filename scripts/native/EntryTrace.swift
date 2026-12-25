import Foundation

// Only fixed categories and numeric counts leave the scan. Never copy titles,
// account names, document URLs, messages, balances or raw identifiers to logs.
struct EntryTrace: Codable {
    var visited = 0
    var unreadable = 0
    var roles = [String:Int]()
    var web = [String:Int]()
    var hints = [String]()
    var navigation = [String]()
    var scopes = [String:Int]()

    // Only these packaged Doubao pages may expose the account menu. They
    // cannot establish activity ownership or authorize a reward button.
    static func embeddedShell(_ u: URL) -> Bool {
        guard let host = u.host?.lowercased(), u.user == nil, u.password == nil, u.port == nil else { return false }
        switch u.scheme {
        case "chrome":
            return ["doubao-chat","doubao-home","doubao-side-panel","doubaowork-chat",
                    "doubaowork-home","doubaowork-side-panel"].contains(host)
        case "doubao": return host == "doubao-chat"
        default: return false
        }
    }

    static func sidebar(_ ids: [String]) -> Bool {
        ids.contains { id in
            let parts = id.lowercased().split(separator:"_").map(String.init)
            return parts.contains { ["sidebar","sidebar-footer","sidebar-bottom","side-bar","user-menu",
                "user-panel","user-info","profile-menu","account-menu","user-popover","avatar-container",
                "sidebar-user-info","sidebar-user","user-avatar","personal-menu"].contains($0) }
        }
    }

    static func webKind(_ raw: String) -> String {
        if Rules.activityURL(raw) { return "doubao-activity" }
        guard !raw.isEmpty, let u = URL(string: raw) else { return "no-url" }
        if embeddedShell(u) { return "doubao-internal-shell" }
        if u.scheme == "file" { return "local" }
        if u.scheme == "https", u.user == nil, u.password == nil, u.port == nil || u.port == 443 {
            let host = u.host?.lowercased() ?? ""
            if ["www.doubao.com","doubao.com"].contains(host) {
                if ["","/","/chat"].contains(u.path) || u.path.hasPrefix("/chat/") { return "doubao-shell" }
                return "doubao-other"
            }
            if ["workbuddy.cn","www.workbuddy.cn","copilot.tencent.com"].contains(host) { return "buddy-site" }
        }
        if ["chrome","doubao","about","chrome-extension"].contains(u.scheme ?? "") { return "unrecognized-built-in" }
        return "other"
    }

    mutating func mark(_ role: String) {
        visited += 1
        let allowed = ["AXGroup","AXButton","AXLink","AXStaticText","AXWebArea","AXWindow",
                       "AXImage","AXMenu","AXMenuItem","AXToolbar","AXScrollArea","AXPopUpButton"]
        roles[allowed.contains(role) ? role : "other",default:0] += 1
    }

    mutating func inspect(_ key: Int, _ role: String, _ fields: [String], _ ids: [String],
                          _ path: [Int], _ direct: Bool, _ ancestor: Int?) {
        guard hints.count < 64 else { return }
        let terms = ["用户头像","个人头像","头像","个人中心","账号菜单","账户菜单","个人版","个人空间",
                     "个人账户","个人账号","我的账号","用户菜单","个人设置","我的积分","积分中心",
                     "免费用豆包工作","免费用豆包","Buddy加油站","加油站","今日可领","今日已领取","今日已领",
                     "每日签到","今日签到","签到成功","已签到","立即签到","签到领取","立即领取",
                     "每日可领","领取积分","今日已签到","已完成","签到","免费积分","积分明细","额度明细"]
        var tags = [String]()
        for (idx, field) in fields.enumerated() {
            let v = field.filter { !$0.isWhitespace }
            if v.count > 45 || v.isEmpty { continue }
            if let account = Rules.doubaoAccountDisplayName, v == account {
                tags.append("f\(idx):account-match")
            } else if let term = terms.first(where: { v.contains($0) }) {
                tags.append("f\(idx):" + term + (term == v ? "=" : "~"))
            }
        }
        for name in ["avatar","profile","user-menu","user-info","fuel","check-in","checkin","sign-in","credit","sidebar-user","account-trigger","menu-signin","avatar-top","menu-trigger","sidebar","user-panel","main-user","user-name"] {
            if ids.contains(where:{ $0.lowercased().contains(name) }) { tags.append("id:" + name) }
        }
        if tags.isEmpty || tags == ["id:sidebar"] { return }
        let safeRole = ["AXGroup","AXButton","AXLink","AXStaticText","AXImage","AXMenuItem","AXMenuButton","AXPopUpButton"].contains(role) ? role : "other"
        hints.append("\(key) \(safeRole) \(tags.joined(separator: ",")) press=\(direct) parentAction=\(ancestor ?? -1) path=\(Array(path.prefix(5)))")
    }
}
