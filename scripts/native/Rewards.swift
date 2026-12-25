import Foundation
import CryptoKit

struct RewardApp: Codable, Equatable {
    let bundle: String
    let team: String
    let path: String
    var name: String { URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent }
    var key: String { team + "." + bundle }

    var valid: Bool {
        guard team.range(of:"^[A-Z0-9]{10}$", options:.regularExpression) != nil,
              bundle.range(of:"^[A-Za-z0-9][A-Za-z0-9.-]{1,159}$",options:.regularExpression) != nil,
              !bundle.contains(".."), path.hasSuffix(".app"),
              !path.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains),
              URL(fileURLWithPath:path).standardizedFileURL.path == path else { return false }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return (path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/")) &&
            !path.contains(".app/") && !path.contains("/../")
    }

    var discoverable: Bool {
        valid && Self.canInspect(bundle:bundle,path:path)
    }

    static func canInspect(bundle:String,path:String) -> Bool {
        let id = bundle.lowercased()
        let name = URL(fileURLWithPath:path).lastPathComponent.lowercased()
        guard !["doubao.app","豆包.app","豆包工作.app","workbuddy.app","workbuddy ai.app","签到助手.app"].contains(name)
              else { return false }
        let excluded = [
            "com.apple.", "com.bot.pc.doubao", "com.work.pc.doubao", "com.tencent.workbuddy",
            "local.dailycheckin.", "com.google.chrome", "org.chromium.", "org.mozilla.",
            "com.microsoft.edgemac", "company.thebrowser.", "com.brave.browser", "com.operasoftware.",
            "com.vivaldi.", "com.duckduckgo.", "app.zen-browser.", "com.agilebits.", "com.1password.",
            "com.bitwarden.", "com.lastpass.", "com.keepass", "org.keepassxc.", "com.dashlane.",
            "com.openai.", "com.anthropic.", "com.tinyspeck.slackmacgap", "com.microsoft.teams",
            "com.tencent.xinwechat", "com.tencent.wework", "com.tencent.qq", "com.hnc.discord",
            "org.telegram.", "ru.keepcoder.telegram", "net.whatsapp.", "org.whispersystems.",
            "com.bytedance.feishu", "com.bytedance.lark", "com.electron.lark", "com.alibaba.dingtalk",
            "com.microsoft.vscode", "com.todesktop.230313mzl4w4u92", "com.jetbrains.", "com.sublimetext.",
            "com.microsoft.outlook", "com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint"
        ]
        return !id.isEmpty && !excluded.contains(where:id.hasPrefix)
    }
}

struct RewardButton: Codable, Equatable {
    let title: String
    let fingerprint: String

    init(_ item: Item, evidence: [Item]) {
        title = item.text
        // A changing count is not an identity. No raw account, nearby text or
        // accessibility identifier is persisted.
        let words = Set(evidence.map { $0.text.replacingOccurrences(of:"[0-9]+",with:"#",options:.regularExpression) })
        let value = [item.role,item.identifier,item.text] + words.sorted()
        fingerprint = SHA256.hash(data:Data(value.joined(separator:"\u{001F}").utf8))
            .map { String(format:"%02x",$0) }.joined()
    }
}

struct RewardGrant: Codable, Equatable {
    enum Choice: String, Codable { case pending, enabled, ignored }
    let app: RewardApp
    let button: RewardButton
    var choice: Choice
}

enum RewardPlan: Equatable {
    case candidate(Int, RewardButton)
    case completed
    case blocked
    case none
}

enum Rewards {
    private static func together(_ a: Item, _ b: Item) -> Bool {
        if a.key == b.key { return true }
        guard !a.trail.isEmpty, !b.trail.isEmpty, a.near(b,2),
              let x = a.bounds, let y = b.bounds, x.height > 0, y.height > 0 else { return false }
        return abs(x.midY - y.midY) < 100 && abs(x.midX - y.midX) < 440
    }

    static func plan(_ items: [Item]) -> RewardPlan {
        let usable = items.filter { !$0.activity && !$0.notice && $0.card == nil }
        let candidates = usable.filter {
            $0.role == "AXButton" && $0.press == $0.key && $0.bounds != nil && RewardLabels.action($0.text)
        }
        let done = usable.filter { RewardLabels.complete($0.text) }
        guard !candidates.isEmpty || !done.isEmpty else { return .none }
        let risks = usable.filter { RewardLabels.unsafe($0.text) }
        if risks.contains(where: { row in
            ["验证码","安全验证","请先登录","登录后领取","考勤","会议签到","上下班","定位签到",
             "verificationrequired","captcha","clockin","attendance"].contains(where:row.text.lowercased().contains)
        }) { return .blocked }
        if !done.isEmpty && !candidates.isEmpty { return .blocked }
        guard candidates.count <= 1 else { return .blocked }
        let anchors = candidates.isEmpty ? done : candidates
        for item in anchors {
            let local = usable.filter { together(item,$0) }
            guard !risks.contains(where:{ together(item,$0) }) else { return .blocked }
            let evidence = local.filter {
                RewardLabels.daily($0.text) || RewardLabels.reward($0.text) || RewardLabels.pointsLabel($0.text)
            }
            guard evidence.contains(where:{ RewardLabels.daily($0.text) }),
                  evidence.contains(where:{ RewardLabels.reward($0.text) || RewardLabels.pointsLabel($0.text) }) else { continue }
            if candidates.isEmpty { return .completed }
            return .candidate(item.key,RewardButton(item,evidence:evidence))
        }
        return .none
    }
}


// Candidate persistence is limited to the current app identity, the recognized
// button label and its fingerprint. This store has no claim or daily-record API.
struct RewardStore {
    let root: URL
    private var grantsURL: URL { root.appendingPathComponent("reward-apps.json") }

    func grants() throws -> [RewardGrant] {
        guard FileManager.default.fileExists(atPath:grantsURL.path) else { return [] }
        let fileInfo = try grantsURL.resourceValues(forKeys:[.isSymbolicLinkKey])
        let owner = try FileManager.default.attributesOfItem(atPath:grantsURL.path)[.ownerAccountID] as? NSNumber
        guard fileInfo.isSymbolicLink != true, let owner, owner.uint32Value == getuid() else {
            throw CocoaError(.fileReadNoPermission)
        }
        let decoded = try JSONDecoder().decode([RewardGrant].self,from:Data(contentsOf:grantsURL))
        guard Set(decoded.map { $0.app.key }).count == decoded.count,
              decoded.allSatisfy({ $0.app.discoverable && RewardLabels.action($0.button.title) &&
                  $0.button.fingerprint.range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return decoded.map { entry in
            guard entry.choice == .enabled else { return entry }
            var review = entry
            review.choice = .pending
            return review
        }
    }

    @discardableResult
    func discover(_ app: RewardApp, button: RewardButton) throws -> Bool {
        var existing = try grants()
        if existing.contains(where: { $0.app.bundle == app.bundle && $0.choice == .ignored }) { return false }
        let entry = RewardGrant(app:app,button:button,choice:.pending)
        guard !existing.contains(entry) else { return false }
        existing.removeAll { $0.app.bundle == app.bundle }
        existing.append(entry)
        let data = try JSONEncoder().encode(existing)
        try data.write(to:grantsURL,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:grantsURL.path)
        return true
    }

    func toggleIgnored(_ grant: RewardGrant) throws {
        var list = try grants()
        guard let index = list.firstIndex(where: { $0.app.key == grant.app.key }),
              list[index].button == grant.button,
              list[index].choice == grant.choice else { throw CocoaError(.fileReadCorruptFile) }
        list[index].choice = list[index].choice == .ignored ? .pending : .ignored
        try JSONEncoder().encode(list).write(to:grantsURL,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:grantsURL.path)
    }
}
