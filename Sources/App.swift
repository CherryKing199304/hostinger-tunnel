import AppKit

@main
struct HostingerTunnelApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = TunnelAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

final class TunnelAppDelegate: NSObject, NSApplicationDelegate {
    private let work = DispatchQueue(label: "HostingerTunnel.Lifecycle")
    private let tunnel = SSHTunnel()
    private let store = ConfigurationStore()
    private var configuration: TunnelConfiguration?
    private var statusItem: NSStatusItem!
    private let status = NSMenuItem(title: NSLocalizedString("switch.off", comment: "隧道状态"), action: nil, keyEquivalent: "")
    private let toggle = NSMenuItem(title: NSLocalizedString("switch.enable", comment: "连接按钮"), action: #selector(toggleSwitch), keyEquivalent: "")
    private let detail = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let scope = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let settings = NSMenuItem(title: NSLocalizedString("settings.open", comment: "设置菜单"), action: #selector(openSettings), keyEquivalent: ",")
    private let quit = NSMenuItem(title: NSLocalizedString("app.quit", comment: "退出按钮"), action: #selector(quitApp), keyEquivalent: "q")
    private var busy = false
    private var active = false
    private var readyToQuit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        status.isEnabled = false
        detail.isEnabled = false
        detail.isHidden = true
        toggle.target = self
        quit.target = self
        settings.target = self
        menu.addItem(status)
        menu.addItem(toggle)
        menu.addItem(settings)
        menu.addItem(.separator())
        scope.isEnabled = false
        menu.addItem(scope)
        menu.addItem(detail)
        menu.addItem(.separator())
        menu.addItem(quit)
        statusItem.menu = menu
        // SSH 退出回调只排队，由生命周期串行队列负责清理。
        tunnel.onUnexpectedExit = { [weak self] in
            guard let self else { return }
            self.work.async {
                guard !self.tunnel.isRunning else { return }
                self.tunnel.stop()
                self.complete(active: false, error: NSLocalizedString("ssh.lost", comment: "隧道断开提示"))
            }
        }
        do {
            configuration = try store.load()
            display(active: false)
        } catch {
            display(active: false, error: error.localizedDescription)
        }
        if CommandLine.arguments.contains("--start") { toggleSwitch() }
    }

    private func begin(_ key: String) {
        busy = true
        status.title = NSLocalizedString(key, comment: "操作进度")
        setIndicator(symbol: "…")
        statusItem.button?.toolTip = status.title
        toggle.isEnabled = false
        settings.isEnabled = false
        quit.isEnabled = false
        detail.isHidden = true
    }

    private func display(active: Bool, error: String? = nil) {
        busy = false
        self.active = active
        status.title = NSLocalizedString(active ? "switch.on" : "switch.off", comment: "隧道状态")
        let dotColor: NSColor? = error != nil ? .systemRed : (active ? .systemGreen : nil)
        setIndicator(symbol: active || error != nil ? "●" : "○", color: dotColor)
        statusItem.button?.toolTip = error ?? status.title
        toggle.title = NSLocalizedString(active ? "switch.disable" : "switch.enable", comment: "连接按钮")
        toggle.state = active ? .on : .off
        toggle.isEnabled = true
        settings.isEnabled = !active
        quit.isEnabled = true
        scope.title = configuration.map {
            String(format: NSLocalizedString("scope.description", comment: "使用范围与本地端口"), "127.0.0.1:\($0.socksPort)")
        } ?? NSLocalizedString("scope.unconfigured", comment: "首次配置提示")
        detail.title = error ?? ""
        detail.isHidden = error == nil
    }

    private func setIndicator(symbol: String, color: NSColor? = nil) {
        let title = NSMutableAttributedString(string: "HT \(symbol)", attributes: [.foregroundColor: NSColor.labelColor])
        if let color {
            // 仅给状态圆点着色，HT 文字跟随系统菜单栏外观。
            title.addAttribute(.foregroundColor, value: color, range: NSRange(location: 3, length: (symbol as NSString).length))
        }
        statusItem.button?.attributedTitle = title
    }

    private func complete(active: Bool, error: String? = nil, quitAfter: Bool = false) {
        DispatchQueue.main.async {
            self.display(active: active, error: error)
            if quitAfter {
                self.readyToQuit = true
                NSApplication.shared.terminate(nil)
            }
        }
    }

    @objc private func toggleSwitch() {
        guard !busy else { return }
        if active { stop(quitAfter: false); return }
        if configuration == nil { openSettings() }
        guard let configuration else { return }
        begin("progress.connect")
        work.async {
            do {
                try self.tunnel.start(configuration: configuration)
                self.complete(active: true)
            } catch {
                self.tunnel.stop()
                self.complete(active: false, error: error.localizedDescription)
            }
        }
    }

    @objc private func openSettings() {
        guard !busy, !active else { return }
        let initial = configuration
        let fields: [(String, NSTextField)] = [
            ("settings.host", NSTextField(string: initial?.host ?? "")),
            ("settings.sshPort", NSTextField(string: String(initial?.sshPort ?? 22))),
            ("settings.username", NSTextField(string: initial?.username ?? "")),
            ("settings.identity", NSTextField(string: initial?.identityFile ?? "")),
            ("settings.interface", NSTextField(string: initial?.bindInterface ?? "")),
            ("settings.socksPort", NSTextField(string: String(initial?.socksPort ?? 19181)))
        ]
        let grid = NSGridView(views: fields.map { key, field in
            field.widthAnchor.constraint(equalToConstant: 260).isActive = true
            return [NSTextField(labelWithString: NSLocalizedString(key, comment: "设置字段")), field]
        })
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.setContentHuggingPriority(.required, for: .horizontal)
        grid.frame.size = grid.fittingSize
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("settings.title", comment: "设置标题")
        alert.informativeText = NSLocalizedString("settings.guidance", comment: "SSH 认证说明")
        alert.accessoryView = grid
        alert.addButton(withTitle: NSLocalizedString("settings.save", comment: "保存按钮"))
        alert.addButton(withTitle: NSLocalizedString("settings.cancel", comment: "取消按钮"))
        NSApplication.shared.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            let values = fields.map { $0.1.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
            do {
                guard let sshPort = Int(values[1]), let socksPort = Int(values[5]) else {
                    throw TunnelError.message(NSLocalizedString("config.invalidPort", comment: "端口校验错误"))
                }
                let updated = TunnelConfiguration(host: values[0], sshPort: sshPort, username: values[2], identityFile: values[3].isEmpty ? nil : values[3], bindInterface: values[4].isEmpty ? nil : values[4], socksPort: socksPort)
                try updated.validate()
                try store.save(updated)
                configuration = updated
                display(active: false)
                return
            } catch {
                let failure = NSAlert()
                failure.messageText = NSLocalizedString("settings.error", comment: "保存错误标题")
                failure.informativeText = error.localizedDescription
                failure.runModal()
            }
        }
    }

    private func stop(quitAfter: Bool) {
        begin("progress.stop")
        work.async {
            self.tunnel.stop()
            self.complete(active: false, quitAfter: quitAfter)
        }
    }

    @objc private func quitApp() {
        guard !busy else { return }
        stop(quitAfter: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if readyToQuit { return .terminateNow }
        if !busy { stop(quitAfter: true) }
        return .terminateCancel
    }
}
