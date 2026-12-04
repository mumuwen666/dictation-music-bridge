import Foundation

final class MockMusic: PlaybackControlling {
    var sessions: [MusicPlayer: PlaybackSession] = [:]
    var states: [MusicPlayer: MusicState] = [:]
    var pauseSucceeds = true
    var pauses: [MusicPlayer] = []
    var resumes: [MusicPlayer] = []

    func add(_ player: MusicPlayer, state: MusicState) {
        let pid = pid_t(MusicPlayer.allCases.firstIndex(of: player)! + 100)
        sessions[player] = PlaybackSession(player: player, pid: pid, launchDate: Date(timeIntervalSince1970: 0))
        states[player] = state
    }

    func runningSession(for player: MusicPlayer) -> PlaybackSession? { sessions[player] }

    func state(of session: PlaybackSession) -> MusicState {
        guard sessions[session.player] == session else { return .unavailable }
        return states[session.player] ?? .unavailable
    }

    func pause(_ session: PlaybackSession) -> Bool {
        pauses.append(session.player)
        guard pauseSucceeds, state(of: session) == .playing else { return false }
        states[session.player] = .paused
        return true
    }

    func resume(_ session: PlaybackSession) -> Bool {
        guard state(of: session) == .paused else { return false }
        resumes.append(session.player)
        states[session.player] = .playing
        return true
    }
}

struct Failure: Error { let message: String }
func expect(_ value: @autoclosure () -> Bool, _ message: String) throws {
    if !value() { throw Failure(message: message) }
}

let tests: [(String, () throws -> Void)] = [
    ("only restore players paused by this session", {
        let music = MockMusic()
        music.add(.netease, state: .playing)
        music.add(.qqMusic, state: .paused)
        music.add(.appleMusic, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: MusicPlayer.allCases, at: 0)
        try expect(music.pauses == [.netease, .appleMusic], "Paused an idle or unopened player")
        session.finish()
        try expect(music.resumes == [.netease, .appleMusic], "Restored the wrong players")
        try expect(music.states[.qqMusic] == .paused, "Started previously paused music")
    }),
    ("duplicate start and end notifications are idempotent", {
        let music = MockMusic()
        music.add(.netease, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: [.netease], at: 0)
        session.begin(players: [.netease], at: 0.2)
        session.scheduleEnd(after: 1.2, at: 1)
        session.scheduleEnd(after: 0.35, at: 1.1)
        session.check(at: 1.5, usingInput: false)
        session.finish()
        try expect(music.pauses.count == 1 && music.resumes.count == 1, "Repeated a playback command")
    }),
    ("a failed pause never schedules a resume", {
        let music = MockMusic()
        music.add(.spotify, state: .playing)
        music.pauseSucceeds = false
        let session = DictationSession(music: music)
        session.begin(players: [.spotify], at: 0)
        music.states[.spotify] = .paused
        session.finish()
        try expect(music.resumes.isEmpty, "Resumed music after a failed pause")
    }),
    ("a user resume cancels the automatic resume", {
        let music = MockMusic()
        music.add(.qqMusic, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: [.qqMusic], at: 0)
        music.states[.qqMusic] = .playing
        session.check(at: 1.1, usingInput: true)
        music.states[.qqMusic] = .paused
        session.finish()
        try expect(music.resumes.isEmpty, "Overrode a later user pause")
    }),
    ("relaunching a player invalidates the old session", {
        let music = MockMusic()
        music.add(.appleMusic, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: [.appleMusic], at: 0)
        let old = music.sessions[.appleMusic]!
        music.sessions[.appleMusic] = PlaybackSession(player: .appleMusic, pid: old.pid, launchDate: Date())
        session.finish()
        try expect(music.resumes.isEmpty, "Resumed a new process with a reused PID")
    }),
    ("missing microphone metadata does not end dictation", {
        let music = MockMusic()
        music.add(.netease, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: [.netease], at: 0)
        session.check(at: 3, usingInput: false)
        session.check(at: 30, usingInput: false)
        session.check(at: 60, usingInput: nil)
        try expect(session.isActive && music.resumes.isEmpty, "Resumed before a real end signal")
        session.finish()
    }),
    ("microphone release recovers a missing end notification", {
        let music = MockMusic()
        music.add(.netease, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: [.netease], at: 0)
        session.check(at: 1, usingInput: true)
        session.check(at: 3, usingInput: false)
        session.check(at: 5.1, usingInput: false)
        try expect(!session.isActive && music.resumes == [.netease], "Failed to restore after mic release")
    }),
    ("new speech cancels a pending end", {
        let music = MockMusic()
        music.add(.netease, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: [.netease], at: 0)
        session.scheduleEnd(after: 0.35, at: 1)
        session.begin(players: [.netease], at: 1.1)
        session.check(at: 1.6, usingInput: true)
        try expect(session.isActive && music.resumes.isEmpty, "Ended a restarted dictation")
        session.finish()
    }),
    ("disabling a player restores it and releases its session", {
        let music = MockMusic()
        music.add(.qqMusic, state: .playing)
        let session = DictationSession(music: music)
        session.begin(players: [.qqMusic], at: 0)
        session.release(.qqMusic)
        music.states[.qqMusic] = .paused
        session.finish()
        try expect(music.resumes == [.qqMusic], "Kept control of a disabled player")
    })
]

for (name, test) in tests {
    do {
        try test()
        print("PASS \(name)")
    } catch {
        fputs("FAIL \(name): \(error)\n", stderr)
        exit(1)
    }
}
print("\(tests.count) session regression checks passed")
