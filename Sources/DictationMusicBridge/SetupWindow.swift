import AppKit
import ApplicationServices

protocol SetupActions: AnyObject {
    var enabledPlayers: [MusicPlayer] { get }
    var launchesAtLogin: Bool { get }
    func setPlayer(_ player: MusicPlayer, enabled: Bool)
    func requestAccess()
    func playerStatus(_ player: MusicPlayer, checkConnection: Bool) -> String
    func setLaunchAtLogin(_ enabled: Bool)
    func completeSetup()
}

final class SetupWindow: NSWindowController, NSWindowDelegate {
    private weak var actions: SetupActions?
    private let permissionStatus = NSTextField(labelWithString: "")
    private var playerButtons: [MusicPlayer: NSButton] = [:]
    private var playerStatuses: [MusicPlayer: NSTextField] = [:]
    private let loginButton = NSButton(checkboxWithTitle: "登录 Mac 时自动启动", target: nil, action: nil)

    init(actions: SetupActions) {
        self.actions = actions
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 570, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "设置听写音乐联动"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent()
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func show() {
        refresh()
        showWindow(nil)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()
    }

    func refresh() {
        guard let actions else { return }
        permissionStatus.stringValue = AXIsProcessTrusted() ? "辅助功能已授权" : "网易云和 QQ 音乐需要辅助功能权限"
        for player in MusicPlayer.allCases {
            playerButtons[player]?.state = actions.enabledPlayers.contains(player) ? .on : .off
            playerStatuses[player]?.stringValue = actions.playerStatus(player, checkConnection: false)
        }
        loginButton.state = actions.launchesAtLogin ? .on : .off
    }

    private func buildContent() {
        guard let content = window?.contentView else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -24)
        ])

        let title = NSTextField(labelWithString: "说话时暂停，结束后续播")
        title.font = .systemFont(ofSize: 23, weight: .semibold)
        stack.addArrangedSubview(title)
        addBody("使用 Mac 自带听写时，让正在播放的音乐自动暂停。", to: stack)

        let accessButton = NSButton(title: "打开辅助功能设置", target: self, action: #selector(openAccess))
        let accessRow = NSStackView(views: [accessButton, permissionStatus])
        accessRow.spacing = 10
        permissionStatus.textColor = .secondaryLabelColor
        permissionStatus.font = .systemFont(ofSize: 12)
        stack.addArrangedSubview(accessRow)

        let heading = NSTextField(labelWithString: "选择要联动的播放器")
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        stack.addArrangedSubview(heading)
        let players = NSStackView()
        players.orientation = .vertical
        players.alignment = .leading
        players.spacing = 7
        for player in MusicPlayer.allCases {
            let button = NSButton(checkboxWithTitle: player.displayName, target: self, action: #selector(togglePlayer(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(player.rawValue)
            button.widthAnchor.constraint(equalToConstant: 165).isActive = true
            let status = NSTextField(labelWithString: "")
            status.font = .systemFont(ofSize: 12)
            status.textColor = .secondaryLabelColor
            let row = NSStackView(views: [button, status])
            row.spacing = 8
            players.addArrangedSubview(row)
            playerButtons[player] = button
            playerStatuses[player] = status
        }
        stack.addArrangedSubview(players)
        let checkButton = NSButton(title: "检查播放器连接", target: self, action: #selector(checkConnections))
        stack.addArrangedSubview(checkButton)
        addBody("请先打开常用的播放器。Apple Music 和 Spotify 首次连接时，会请求系统的自动化授权。", to: stack)

        loginButton.target = self
        loginButton.action = #selector(toggleLogin)
        stack.addArrangedSubview(loginButton)
        let footer = NSStackView()
        footer.addArrangedSubview(NSView())
        let done = NSButton(title: "完成", target: self, action: #selector(done))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        footer.addArrangedSubview(done)
        stack.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func addBody(_ text: String, to stack: NSStackView) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        stack.addArrangedSubview(label)
        label.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    @objc private func openAccess() { actions?.requestAccess() }

    @objc private func togglePlayer(_ sender: NSButton) {
        guard let value = sender.identifier?.rawValue, let player = MusicPlayer(rawValue: value) else { return }
        actions?.setPlayer(player, enabled: sender.state == .on)
        refresh()
    }

    @objc private func checkConnections() {
        for player in MusicPlayer.allCases {
            playerStatuses[player]?.stringValue = actions?.playerStatus(player, checkConnection: true) ?? ""
        }
    }

    @objc private func toggleLogin() {
        actions?.setLaunchAtLogin(loginButton.state == .on)
        refresh()
    }

    @objc private func done() {
        actions?.completeSetup()
        close()
    }
}
