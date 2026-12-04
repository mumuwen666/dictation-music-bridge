import Foundation

protocol PlaybackControlling {
    func runningSession(for player: MusicPlayer) -> PlaybackSession?
    func state(of session: PlaybackSession) -> MusicState
    func pause(_ session: PlaybackSession) -> Bool
    func resume(_ session: PlaybackSession) -> Bool
}

extension MusicControl: PlaybackControlling {}

final class DictationSession {
    private let music: PlaybackControlling
    private var paused: [PlaybackSession] = []
    private var releaseAt: TimeInterval?
    private var silentSince: TimeInterval?
    private var observedInput = false
    private var lastStart: TimeInterval = 0
    private var lastPlaybackCheck: TimeInterval = 0
    private(set) var isActive = false

    init(music: PlaybackControlling) {
        self.music = music
    }

    func begin(players: [MusicPlayer], at time: TimeInterval) {
        lastStart = time
        releaseAt = nil
        silentSince = nil
        guard !isActive else { return }
        isActive = true
        observedInput = false
        lastPlaybackCheck = time
        paused = players.compactMap { player in
            guard let session = music.runningSession(for: player),
                  music.state(of: session) == .playing,
                  music.pause(session) else { return nil }
            return session
        }
    }

    func scheduleEnd(after delay: TimeInterval, at time: TimeInterval) {
        guard isActive else { return }
        releaseAt = min(releaseAt ?? time + delay, time + delay)
    }

    func check(at time: TimeInterval, usingInput: Bool?) {
        guard isActive else { return }
        if let releaseAt, time >= releaseAt {
            finish()
            return
        }
        if time - lastPlaybackCheck >= 1 {
            paused.removeAll { music.state(of: $0) == .playing }
            lastPlaybackCheck = time
        }
        // Recover a missing end notification only after seeing the microphone in use.
        // An unrecognized CoreSpeech client must not end a live dictation session.
        if usingInput == true {
            observedInput = true
            silentSince = nil
        } else if usingInput == false, observedInput, time - lastStart > 2.5 {
            silentSince = silentSince ?? time
            if time - (silentSince ?? time) >= 2 { finish() }
        }
    }

    func finish() {
        guard isActive else { return }
        isActive = false
        releaseAt = nil
        for session in paused where music.state(of: session) == .paused {
            _ = music.resume(session)
        }
        paused.removeAll()
    }

    func release(_ player: MusicPlayer) {
        for session in paused where session.player == player && music.state(of: session) == .paused {
            _ = music.resume(session)
        }
        paused.removeAll { $0.player == player }
    }
}
