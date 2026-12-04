import AppKit
import ApplicationServices
import OSLog
import ServiceManagement

private let logger = Logger(subsystem: "local.dictation-music-bridge", category: "playback")

final class DictationBridge: NSObject, NSApplicationDelegate, NSMenuDelegate, SetupActions {
    private let music = MusicControl()
    private lazy var session = DictationSession(music: music)
    private lazy var setup = SetupWindow(actions: self)
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem?
    private var permissionItem: NSMenuItem?
    private var loginItem: NSMenuItem?
    private var playerItems: [MusicPlayer: NSMenuItem] = [:]
    private var verifiedConnections: [MusicPlayer: PlaybackSession] = [:]
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var enabledPlayers: [MusicPlayer] {
        let disabled = defaults.stringArray(forKey: "disabledPlayers") ?? []
        return MusicPlayer.allCases.filter { !disabled.contains($0.rawValue) }
    }

    var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            let alert = NSAlert()
            alert.messageText = "请先将应用拖入「应用程序」"
            alert.informativeText = "完成复制后，请从「应用程序」打开听写音乐联动。"
            alert.addButton(withTitle: "退出")
            NSApp.activate()
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let bundleID = Bundle.main.bundleIdentifier ?? "local.dictation-music-bridge"
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            let alert = NSAlert()
            alert.messageText = "听写音乐联动已经在运行"
            alert.informativeText = "更新版本时，请先从菜单栏退出旧版本，再打开新版本。"
            alert.addButton(withTitle: "退出")
            NSApp.activate()
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        buildMenu()
        observeDictation()
        if CommandLine.arguments.contains("--register-login") { setLaunchAtLogin(true) }
        if !defaults.bool(forKey: "hasCompletedSetup") || CommandLine.arguments.contains("--setup") { setup.show() }
        logger.notice("Bridge started")
    }

    func applicationWillTerminate(_ notification: Notification) {
        for observer in observers { DistributedNotificationCenter.default().removeObserver(observer) }
        timer?.invalidate()
        session.finish()
    }

    func menuWillOpen(_ menu: NSMenu) {
        permissionItem?.title = AXIsProcessTrusted() ? "辅助功能：已授权" : "授予辅助功能权限…"
        for player in MusicPlayer.allCases {
            playerItems[player]?.state = enabledPlayers.contains(player) ? .on : .off
        }
        loginItem?.state = launchesAtLogin ? .on : .off
        loginItem?.title = SMAppService.mainApp.status == .requiresApproval
            ? "在系统设置中允许登录时启动…" : "登录时启动"
    }

    private func buildMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "听写音乐联动")
        item.button?.toolTip = "听写音乐联动"
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(NSMenuItem(title: "听写音乐联动", action: nil, keyEquivalent: ""))
        _ = add("设置与使用说明…", #selector(showSetup), to: menu)
        permissionItem = add("辅助功能权限", #selector(requestAccess), to: menu)
        let players = NSMenu()
        for player in MusicPlayer.allCases {
            let entry = add(player.displayName, #selector(togglePlayer(_:)), to: players)
            entry.representedObject = player.rawValue
            playerItems[player] = entry
        }
        let playerMenu = NSMenuItem(title: "联动播放器", action: nil, keyEquivalent: "")
        playerMenu.submenu = players
        menu.addItem(playerMenu)
        loginItem = add("登录时启动", #selector(toggleLogin), to: menu)
        menu.addItem(.separator())
        _ = add("退出听写音乐联动", #selector(quit), to: menu)
        item.menu = menu
        statusItem = item
    }

    private func observeDictation() {
        let center = DistributedNotificationCenter.default()
        for name in ["DictationIMNotificationWillStartListening", "DictationIMNotificationStartedListening",
                     "DictationIMNotificationStoppedListening", "DictationIMNotificationDidExitDictationMode"] {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                switch name {
                case "DictationIMNotificationWillStartListening", "DictationIMNotificationStartedListening":
                    self.session.begin(players: self.enabledPlayers, at: self.now)
                    if self.timer == nil {
                        self.timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                            self?.checkSession()
                        }
                    }
                case "DictationIMNotificationStoppedListening":
                    self.session.scheduleEnd(after: 1.2, at: self.now)
                default:
                    self.session.scheduleEnd(after: 0.35, at: self.now)
                }
            })
        }
    }

    private func checkSession() {
        session.check(at: now, usingInput: AudioActivity.isCoreSpeechUsingInput())
        if !session.isActive {
            timer?.invalidate()
            timer = nil
        }
    }

    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    @objc private func showSetup() { setup.show() }

    @objc func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func playerStatus(_ player: MusicPlayer, checkConnection: Bool) -> String {
        guard enabledPlayers.contains(player) else { return "未启用" }
        guard let running = music.runningSession(for: player) else { return "未运行" }
        guard checkConnection else {
            return verifiedConnections[player] == running ? "已连接" : "已运行，点检查验证"
        }
        guard music.requestAutomationAccess(for: player) else {
            verifiedConnections.removeValue(forKey: player)
            return "需要授权，请在系统设置中允许控制"
        }
        switch music.state(of: running) {
        case .playing:
            verifiedConnections[player] = running
            return "已连接 · 正在播放"
        case .paused:
            verifiedConnections[player] = running
            return "已连接 · 已暂停"
        case .unavailable:
            verifiedConnections.removeValue(forKey: player)
            return "未能读取状态，请检查授权或载入一首歌"
        }
    }

    func setPlayer(_ player: MusicPlayer, enabled: Bool) {
        var disabled = Set(defaults.stringArray(forKey: "disabledPlayers") ?? [])
        if enabled { disabled.remove(player.rawValue) } else { disabled.insert(player.rawValue) }
        defaults.set(disabled.sorted(), forKey: "disabledPlayers")
        if !enabled {
            verifiedConnections.removeValue(forKey: player)
            session.release(player)
        }
    }

    @objc private func togglePlayer(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let player = MusicPlayer(rawValue: value) else { return }
        setPlayer(player, enabled: !enabledPlayers.contains(player))
    }

    @objc private func toggleLogin() { setLaunchAtLogin(!launchesAtLogin) }

    func setLaunchAtLogin(_ enabled: Bool) {
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        do {
            if enabled {
                if !launchesAtLogin { try SMAppService.mainApp.register() }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logger.error("Login item update failed: \(error.localizedDescription, privacy: .public)")
            let alert = NSAlert()
            alert.messageText = "无法更新登录启动设置"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func completeSetup() { defaults.set(true, forKey: "hasCompletedSetup") }

    @objc private func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--status") {
    let music = MusicControl()
    print("Accessibility: \(AXIsProcessTrusted())")
    for player in MusicPlayer.allCases {
        let state = music.runningSession(for: player).map { String(describing: music.state(of: $0)) } ?? "not running"
        print("\(player.displayName): \(state)")
    }
} else {
    let app = NSApplication.shared
    let delegate = DictationBridge()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    app.run()
}
