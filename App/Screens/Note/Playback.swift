import AVFAudio
import GoatolaKit
import Observation

/// Plays both tracks of a recording together from one moment.
@MainActor @Observable
final class Playback: NSObject, AVAudioPlayerDelegate {
    private(set) var isPlaying = false
    private(set) var problem: String?
    private(set) var players: [AVAudioPlayer] = []

    func play(_ folder: URL, fromMs: Int) {
        stop()
        let start = Double(fromMs) / 1_000
        // One track can be missing, such as when only the mic was recorded.
        players = AudioSource.allCases.compactMap { source in
            guard let player = try? AVAudioPlayer(contentsOf: RecordingFiles.url(for: source, in: folder)),
                player.duration > start
            else { return nil }
            player.currentTime = start
            player.delegate = self
            return player.prepareToPlay() ? player : nil
        }
        guard let first = players.first else {
            problem = "The recording of this moment could not be opened."
            return
        }
        let together = first.deviceCurrentTime + 0.05
        for player in players { player.play(atTime: together) }
        isPlaying = true
    }

    func stop() {
        for player in players { player.stop() }
        players = []
        isPlaying = false
        problem = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor in
            players.removeAll { ObjectIdentifier($0) == finished }
            if players.isEmpty { isPlaying = false }
        }
    }
}
