import AVFoundation

final class WhiteNoise {
    private static let fadeDuration: TimeInterval = 0.18
    private var player: AVAudioPlayer?
    private var stopDelay: Timer?
    private var volume: Float = 0.15
    private var ducked = false

    private var playbackVolume: Float { ducked ? volume * 0.3 : volume }

    deinit {
        stopDelay?.invalidate()
    }

    @discardableResult
    func setPlaying(_ playing: Bool) -> Bool {
        if playing {
            stopDelay?.invalidate()
            stopDelay = nil
            if player == nil {
                guard let audio = try? AVAudioPlayer(data: Self.noiseWave, fileTypeHint: AVFileType.wav.rawValue) else {
                    return false
                }
                audio.numberOfLoops = -1
                player = audio
            }
            guard let player else { return false }
            if !player.isPlaying {
                player.volume = 0
                guard player.play() else { return false }
            }
            player.setVolume(playbackVolume, fadeDuration: Self.fadeDuration)
        } else if let player, player.isPlaying, stopDelay == nil {
            player.setVolume(0, fadeDuration: Self.fadeDuration)
            let timer = Timer(timeInterval: Self.fadeDuration, repeats: false) { [weak self] _ in
                self?.player?.stop()
                self?.stopDelay = nil
            }
            stopDelay = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        return true
    }

    func stopImmediately() {
        stopDelay?.invalidate()
        stopDelay = nil
        player?.stop()
    }

    func setVolume(_ volume: Float) {
        self.volume = volume.isFinite ? min(max(volume, 0), 1) : 0.15
        updatePlaybackVolume()
    }

    func setDucked(_ ducked: Bool) {
        guard self.ducked != ducked else { return }
        self.ducked = ducked
        updatePlaybackVolume()
    }

    private func updatePlaybackVolume() {
        if let player, player.isPlaying, stopDelay == nil {
            player.setVolume(playbackVolume, fadeDuration: Self.fadeDuration)
        }
    }

    // A mono PCM loop. A gentle low-pass mix takes the edge off high frequencies.
    private static let noiseWave: Data = {
        let sampleRate: UInt32 = 44_100
        let sampleCount = Int(sampleRate) * 8
        var samples = [Int16]()
        samples.reserveCapacity(sampleCount)
        var random: UInt32 = 0x4b71_193d
        var softened: Float = 0
        for _ in 0..<sampleCount {
            random ^= random << 13
            random ^= random >> 17
            random ^= random << 5
            let white = Float(Int32(bitPattern: random)) / 2_147_483_648
            softened += 0.20 * (white - softened)
            let sample = 0.18 * (0.55 * white + 0.45 * softened)
            samples.append(Int16(sample * Float(Int16.max)).littleEndian)
        }

        let sampleBytes = UInt32(sampleCount * MemoryLayout<Int16>.size)
        var data = Data(capacity: 44 + Int(sampleBytes))
        func append<T: FixedWidthInteger>(_ value: T) {
            var bytes = value.littleEndian
            withUnsafeBytes(of: &bytes) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(36 + sampleBytes)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))       // Size of the PCM format chunk
        append(UInt16(1))       // PCM format
        append(UInt16(1))       // Mono
        append(sampleRate)
        append(sampleRate * 2)  // Bytes per second
        append(UInt16(2))       // Bytes per sample frame
        append(UInt16(16))      // Bits per sample
        data.append(contentsOf: "data".utf8)
        append(sampleBytes)
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }()
}
