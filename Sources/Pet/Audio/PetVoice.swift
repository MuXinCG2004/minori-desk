import AVFoundation

enum PetVoiceCue: String, CaseIterable {
    case focusStart = "focus-start"
    case restStart = "break-start"
    case restReading = "break-reading"
    case restTea = "tea-break"
    case focusFinished = "focus-finished"
    case focusPaused = "focus-paused"
    case focusReminder = "focus-reminder"
    case focusTime = "focus-time"
    case focusQuiet = "focus-quiet"
}

final class PetVoice {
    private let bundle: Bundle
    private var player: AVAudioPlayer?

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    var isPlaying: Bool { player?.isPlaying == true }

    func play(_ cue: PetVoiceCue) -> TimeInterval? {
        stop()
        guard let url = bundle.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Voice"),
              let audio = try? AVAudioPlayer(contentsOf: url), audio.play() else {
            return nil
        }
        player = audio
        return audio.duration
    }

    func stop() {
        player?.stop()
        player = nil
    }
}
