import Foundation

@main
struct MusicControlTests {
    static func main() {
        // Codes are defined by the Apple Music / Spotify scripting dictionaries.
        precondition(MusicState(playerStateCode: 0x6B505350) == .playing) // kPSP
        precondition(MusicState(playerStateCode: 0x6B505370) == .paused) // kPSp
        precondition(MusicState(playerStateCode: 0x6B505353) == .unavailable) // kPSS: stopped
        precondition(MusicState(playerStateCode: 0x6B505346) == .unavailable) // kPSF: fast forwarding
        precondition(MusicState(playerStateCode: 0x6B505352) == .unavailable) // kPSR: rewinding
        precondition(MusicState(playerStateCode: 0) == .unavailable)

        // A stale or mismatched identity must fail before an Apple event is sent.
        let control = MusicControl()
        let stale = PlaybackSession(player: .appleMusic, pid: -1, launchDate: nil)
        precondition(control.state(of: stale) == .unavailable)
        precondition(!control.pause(stale))
        precondition(!control.resume(stale))
        let wrongApp = PlaybackSession(player: .spotify, pid: getpid(), launchDate: nil)
        precondition(control.state(of: wrongApp) == .unavailable)
        precondition(!control.pause(wrongApp))
        precondition(!control.resume(wrongApp))
        print("MusicControl state and process-identity checks passed")
    }
}
