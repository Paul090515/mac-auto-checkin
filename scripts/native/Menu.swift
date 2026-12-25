import AppKit

final class HelperMenu: NSObject, NSMenuDelegate {
    var onShow: (() -> Void)?
    var onToggleDiscovery: (() -> Void)?
    var onIgnore: ((RewardGrant) -> Void)?
    var onQuit: (() -> Void)?

    private let statusItem = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    private let menu = NSMenu(title:"签到助手")
    private let discoveryItem = NSMenuItem(title:"发现其他应用的免费签到入口",action:#selector(toggleDiscovery),keyEquivalent:"")
    private let results = NSMenu(title:"已发现的入口")
    private let quitItem = NSMenuItem(title:"退出签到助手",action:#selector(quit),keyEquivalent:"")
    private var currentGrants = [RewardGrant]()
    private var trusted = false

    override init() {
        super.init()
        configureMenu()
    }

    func render(grants: [RewardGrant], trusted: Bool, enabled: Bool, error: String?) {
        self.currentGrants = grants
        self.trusted = trusted

        let waiting = grants.filter { $0.choice != .ignored }.count
        statusItem.button?.title = waiting > 0 ? " \(waiting)" : ""
        discoveryItem.state = enabled ? .on : .off
        discoveryItem.isEnabled = trusted
        if !trusted {
            discoveryItem.title = "发现入口（需要辅助功能权限）"
        } else {
            discoveryItem.title = enabled ? "发现其他应用的免费签到入口（已开启）" : "发现其他应用的免费签到入口（已暂停）"
        }

        results.removeAllItems()
        if !trusted {
            results.addItem(NSMenuItem(title:"请在系统设置的辅助功能中允许签到助手",action:nil,keyEquivalent:""))
        } else if let error, !error.isEmpty {
            results.addItem(NSMenuItem(title:error,action:nil,keyEquivalent:""))
        } else {
            let visible = grants.sorted { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
            if visible.isEmpty {
                results.addItem(NSMenuItem(title:enabled ? "等待你打开其他应用的签到页面" : "暂无已发现的免费签到入口",action:nil,keyEquivalent:""))
            } else {
                for grant in visible {
                    let state = grant.choice == .ignored ? "已忽略" : "待查看"
                    let appItem = NSMenuItem(title:grant.app.name + " · " + state,action:nil,keyEquivalent:"")
                    let details = NSMenu(title:grant.app.name)
                    details.addItem(NSMenuItem(title:"入口：\(grant.button.title)",action:nil,keyEquivalent:""))
                    details.addItem(NSMenuItem(title:"应用身份：\(grant.app.bundle)",action:nil,keyEquivalent:""))
                    details.addItem(NSMenuItem(title:"开发者：\(grant.app.team)",action:nil,keyEquivalent:""))
                    details.addItem(NSMenuItem(title:"位置：\(grant.app.path)",action:nil,keyEquivalent:""))
                    details.addItem(.separator())
                    let actionTitle = grant.choice == .ignored ? "恢复到待查看" : "忽略此应用"
                    let ignore = NSMenuItem(title:actionTitle,action:#selector(toggleIgnored(_:)),keyEquivalent:"")
                    ignore.target = self
                    ignore.representedObject = grant.app.key
                    details.addItem(ignore)
                    appItem.submenu = details
                    results.addItem(appItem)
                }
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) { onShow?() }

    @objc private func toggleDiscovery() {
        guard trusted else { return }
        onToggleDiscovery?()
    }

    @objc private func toggleIgnored(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String,
              let grant = currentGrants.first(where:{$0.app.key == key}) else { return }
        onIgnore?(grant)
    }

    @objc private func quit() { onQuit?() }

    private func configureMenu() {
        statusItem.button?.image = NSImage(systemSymbolName:"checkmark.circle",accessibilityDescription:"签到入口发现")
        if statusItem.button?.image == nil { statusItem.button?.title = "✓" }
        statusItem.button?.toolTip = "签到入口发现"
        menu.delegate = self
        menu.autoenablesItems = false
        discoveryItem.target = self
        discoveryItem.action = #selector(toggleDiscovery)
        quitItem.target = self
        quitItem.action = #selector(quit)
        results.autoenablesItems = false

        let mode = NSMenuItem(title:"只读发现 · 不会自动签到",action:nil,keyEquivalent:"")
        mode.isEnabled = false
        menu.addItem(mode)
        menu.addItem(discoveryItem)
        menu.addItem(.separator())
        let resultsItem = NSMenuItem(title:"已发现的签到入口",action:nil,keyEquivalent:"")
        resultsItem.submenu = results
        menu.addItem(resultsItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        statusItem.menu = menu
    }
}
