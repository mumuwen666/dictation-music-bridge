import AppKit
import ApplicationServices
import Carbon

enum MusicPlayer: String, CaseIterable {
    case netease
    case qqMusic
    case appleMusic
    case spotify

    var displayName: String {
        switch self {
        case .netease: return "网易云音乐"
        case .qqMusic: return "QQ音乐"
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }

    var bundleID: String {
        switch self {
        case .netease: return "com.netease.163music"
        case .qqMusic: return "com.tencent.QQMusicMac"
        case .appleMusic: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        }
    }
}

enum MusicState: Equatable {
    case playing
    case paused
    case unavailable

    init(playerStateCode: OSType) {
        switch playerStateCode {
        case 0x6B505350: self = .playing // kPSP
        case 0x6B505370: self = .paused // kPSp
        default: self = .unavailable // Includes stopped (kPSS), seeking, and unknown states.
        }
    }
}

struct PlaybackSession: Equatable {
    let player: MusicPlayer
    let pid: pid_t
    let launchDate: Date?
}

struct MusicControl {
    private static let controlMenus: Set<String> = ["控制", "播放控制", "播放控制栏", "Controls", "Control", "Playback", "Playback Controls"]
    private static let pauseItems: Set<String> = ["暂停", "暂停播放", "暫停", "暫停播放", "Pause", "Pause Playback"]
    private static let playItems: Set<String> = ["播放", "继续播放", "繼續播放", "Play", "Resume", "Play Playback"]

    func runningSession(for player: MusicPlayer) -> PlaybackSession? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID)
            .first(where: { !$0.isTerminated }) else { return nil }
        return PlaybackSession(player: player, pid: app.processIdentifier, launchDate: app.launchDate)
    }

    func state(of session: PlaybackSession) -> MusicState {
        guard isCurrent(session) else { return .unavailable }
        switch session.player {
        case .netease:
            return menuPlaybackControl(for: session)?.state ?? .unavailable
        case .qqMusic:
            return qqPlaybackBarControl(for: session)?.state ?? .unavailable
        case .appleMusic, .spotify:
            return scriptedState(of: session)
        }
    }

    /// Call from a user-initiated setup action, with the selected player already open.
    func requestAutomationAccess(for player: MusicPlayer) -> Bool {
        guard let session = runningSession(for: player) else { return false }
        switch player {
        case .netease, .qqMusic: return AXIsProcessTrusted()
        case .appleMusic, .spotify: return automationAllowed(for: session, askUser: true)
        }
    }

    /// Returns whether a pause command was accepted for a confirmed playing session.
    func pause(_ session: PlaybackSession) -> Bool {
        changePlayback(of: session, from: .playing)
    }

    /// Returns whether a play command was accepted for the same, still-paused process.
    func resume(_ session: PlaybackSession) -> Bool {
        changePlayback(of: session, from: .paused)
    }

    private func isCurrent(_ session: PlaybackSession) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: session.pid), !app.isTerminated else { return false }
        return app.bundleIdentifier == session.player.bundleID && app.launchDate == session.launchDate
    }

    private func changePlayback(of session: PlaybackSession, from expected: MusicState) -> Bool {
        guard isCurrent(session) else { return false }
        switch session.player {
        case .netease:
            guard let control = menuPlaybackControl(for: session), control.state == expected,
                  isCurrent(session) else { return false }
            return AXUIElementPerformAction(control.element, kAXPressAction as CFString) == .success
        case .qqMusic:
            // QQ Music's hidden native menu can retain an old title after playback
            // changes. Read the live bar for state, then invoke the native menu toggle.
            guard qqPlaybackBarControl(for: session)?.state == expected,
                  let control = menuPlaybackControl(for: session), isCurrent(session) else { return false }
            return AXUIElementPerformAction(control.element, kAXPressAction as CFString) == .success
        case .appleMusic, .spotify:
            guard scriptedState(of: session) == expected, isCurrent(session) else { return false }
            // Both players expose separate play/pause events in their scripting dictionaries.
            let command = expected == .playing ? "Paus" : "Play"
            let event = playerEvent(for: session, eventClass: code("hook"), eventID: code(command))
            return send(event) != nil
        }
    }

    private func scriptedState(of session: PlaybackSession) -> MusicState {
        guard automationAllowed(for: session, askUser: false) else { return .unavailable }
        let property = NSAppleEventDescriptor.record()
        property.setDescriptor(NSAppleEventDescriptor(typeCode: OSType(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
        property.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        property.setDescriptor(NSAppleEventDescriptor(typeCode: code("pPlS")), forKeyword: AEKeyword(keyAEKeyData))
        property.setDescriptor(NSAppleEventDescriptor.null(), forKeyword: AEKeyword(keyAEContainer))
        guard let specifier = property.coerce(toDescriptorType: DescType(typeObjectSpecifier)) else { return .unavailable }
        let event = playerEvent(for: session, eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData))
        event.setParam(specifier, forKeyword: AEKeyword(keyDirectObject))
        guard let reply = send(event)?.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else { return .unavailable }
        return MusicState(playerStateCode: reply.enumCodeValue)
    }

    private func automationAllowed(for session: PlaybackSession, askUser: Bool) -> Bool {
        guard isCurrent(session) else { return false }
        let target = NSAppleEventDescriptor(processIdentifier: session.pid)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard),
                                                     AEEventID(typeWildCard), askUser) == noErr
    }

    private func playerEvent(for session: PlaybackSession, eventClass: AEEventClass, eventID: AEEventID) -> NSAppleEventDescriptor {
        // A PID target cannot start an unopened app or redirect to a newly launched player.
        NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID,
                               targetDescriptor: NSAppleEventDescriptor(processIdentifier: session.pid),
                               returnID: AEReturnID(kAutoGenerateReturnID),
                               transactionID: AETransactionID(kAnyTransactionID))
    }

    private func send(_ event: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        guard let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1),
              (reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0) == 0 else { return nil }
        return reply
    }

    private func code(_ value: String) -> OSType {
        value.utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }

    private func accessibilityApplication(for session: PlaybackSession) -> AXUIElement? {
        guard AXIsProcessTrusted(), isCurrent(session) else { return nil }
        let application = AXUIElementCreateApplication(session.pid)
        AXUIElementSetMessagingTimeout(application, 0.3)
        return application
    }

    private func menuPlaybackControl(for session: PlaybackSession) -> (element: AXUIElement, state: MusicState)? {
        guard let application = accessibilityApplication(for: session) else { return nil }
        if let control = menuControl(in: application) { return control }
        if session.player == .netease {
            AXUIElementSetAttributeValue(application, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(application, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            return menuControl(in: application)
        }
        return nil
    }

    private func qqPlaybackBarControl(for session: PlaybackSession) -> (element: AXUIElement, state: MusicState)? {
        guard let application = accessibilityApplication(for: session) else { return nil }
        let windows = attribute(kAXWindowsAttribute, of: application) as? [AXUIElement] ?? []
        let groups = windows.flatMap { playbackGroups(in: $0, depth: 0) }
        guard groups.count == 1 else { return nil }
        // QQ Music exposes this custom bar and its buttons as AXUnknown, with
        // no AXEnabled attribute. Exact labels are usable for reading state.
        let buttons = children(of: groups[0])
        let identified = buttons.filter { attribute(kAXIdentifierAttribute, of: $0) as? String == "com.qqmusic.playorpause" }
        return uniquePlaybackControl(in: identified.isEmpty ? buttons : identified, requireEnabled: false)
    }

    private func menuControl(in application: AXUIElement) -> (element: AXUIElement, state: MusicState)? {
        guard let value = attribute(kAXMenuBarAttribute, of: application),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let menuBar = value as! AXUIElement
        let controls = children(of: menuBar).filter { Self.controlMenus.contains(label(of: $0)) }
        let items = controls.flatMap { children(of: $0) }.flatMap { children(of: $0) }
        return uniquePlaybackControl(in: items)
    }

    private func playbackGroups(in element: AXUIElement, depth: Int) -> [AXUIElement] {
        guard depth < 7 else { return [] }
        if attribute(kAXIdentifierAttribute, of: element) as? String == "com.qqmusic.playgroup" ||
            ["播放控制栏", "播放控制欄", "Playback Controls"].contains(label(of: element)) { return [element] }
        return children(of: element).flatMap { playbackGroups(in: $0, depth: depth + 1) }
    }

    private func uniquePlaybackControl(in items: [AXUIElement], requireEnabled: Bool = true) -> (element: AXUIElement, state: MusicState)? {
        var result: (element: AXUIElement, state: MusicState)?
        for item in items {
            let enabled = attribute(kAXEnabledAttribute, of: item) as? Bool
            if enabled == false || (requireEnabled && enabled != true) { continue }
            let state: MusicState
            if Self.pauseItems.contains(label(of: item)) {
                state = .playing
            } else if Self.playItems.contains(label(of: item)) {
                state = .paused
            } else {
                continue
            }
            guard result == nil else { return nil }
            result = (item, state)
        }
        return result
    }

    private func label(of element: AXUIElement) -> String {
        let title = (attribute(kAXTitleAttribute, of: element) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        return (attribute(kAXDescriptionAttribute, of: element) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
    }

    private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
