import AVFoundation

/// Background sound during focus. The sounds are made here in code, so they add nothing to the size
/// of the app, and each is one short seamless loop, so playing it needs no timers.
final class AmbiencePlayer {
    private let focus: FocusController
    private let settings: SettingsStore
    private var player: AVAudioPlayer?
    private var loaded = Preferences.Ambience.none
    private var previewing: Task<Void, Never>?

    init(focus: FocusController, settings: SettingsStore) {
        self.focus = focus
        self.settings = settings
        focus.observe { [weak self] _ in self?.update() }
        settings.onChange { [weak self] old, new in
            if old.ambience != new.ambience || old.ambienceVolume != new.ambienceVolume { self?.update() }
        }
    }

    var isPlaying: Bool { player?.isPlaying ?? false }

    func update() {
        let wanted = settings.prefs.ambience
        // Quiet once time is up, so the ring stands out, and back if the user keeps going.
        let audible = previewing != nil || (focus.engine.phase == .focus && (focus.engine.status == .running || focus.keepsGoing && !focus.isAway))
        guard wanted != .none, audible else {
            player?.stop()
            player = nil      // gives the memory and the audio hardware back
            loaded = .none
            return
        }
        if loaded != wanted {
            player?.stop()
            player = try? AVAudioPlayer(data: Loop.wav(wanted))
            player?.numberOfLoops = -1
            loaded = wanted
        }
        player?.volume = Float(settings.prefs.ambienceVolume)
        if player?.isPlaying == false { player?.play() }
    }

    /// Plays the chosen sound for a few seconds from Settings.
    func preview() {
        previewing?.cancel()
        previewing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.previewing = nil
            self?.update()
        }
        update()
    }
}

nonisolated private enum Loop {
    static let rate = 22_050

    static func wav(_ kind: Preferences.Ambience) -> Data {
        var samples = kind == .ticking ? ticking() : seamless(noise(kind))
        let peak = samples.reduce(0) { max($0, abs($1)) }
        if peak > 0 { for index in samples.indices { samples[index] *= 0.8 / peak } }

        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + samples.count * 2)); data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(UInt32(samples.count * 2))
        for sample in samples { put(Int16(max(-1, min(1, sample)) * 32_767)) }
        return data
    }

    private static func ticking() -> [Float] {
        var samples = [Float](repeating: 0, count: rate * 2)
        for (second, pitch) in [Float(2100), 1650].enumerated() {
            for index in 0..<(rate / 25) {
                let time = Float(index) / Float(rate)
                samples[second * rate + index] = sin(2 * .pi * pitch * time) * exp(-time * 220) + Float.random(in: -0.25...0.25) * exp(-time * 700)
            }
        }
        return samples
    }

    private static func noise(_ kind: Preferences.Ambience) -> [Float] {
        let count = rate * 17      // 16 seconds plus one to blend the ends
        var samples = [Float](repeating: 0, count: count)
        var low: Float = 0, lower: Float = 0
        for index in 0..<count {
            let white = Float.random(in: -1...1)
            switch kind {
            case .rain:            // hiss with the rumble taken out
                low += 0.35 * (white - low)
                lower += 0.02 * (low - lower)
                samples[index] = low - lower
            case .waves:           // deep noise that swells twice per loop
                low += 0.08 * (white - low)
                let swell = 0.5 - 0.5 * cos(2 * .pi * Float(index) / Float(rate * 8))
                samples[index] = low * (0.25 + 0.75 * swell * swell)
            default:               // brown noise
                low = (low + 0.02 * white) / 1.02
                samples[index] = low
            }
        }
        if kind == .rain {         // a scatter of single drops
            for _ in 0..<900 {
                let start = Int.random(in: 0..<(count - 400)), size = Float.random(in: 0.05...0.35), pitch = Float.random(in: 1800...5200)
                for index in 0..<400 {
                    let time = Float(index) / Float(rate)
                    samples[start + index] += size * sin(2 * .pi * pitch * time) * exp(-time * 420)
                }
            }
        }
        return samples
    }

    /// Fades the extra second at the end into the start, so the loop has no click.
    private static func seamless(_ samples: [Float]) -> [Float] {
        let length = samples.count - rate
        var loop = Array(samples[0..<length])
        for index in 0..<rate {
            let mix = Float(index) / Float(rate)
            loop[index] = samples[index] * mix.squareRoot() + samples[length + index] * (1 - mix).squareRoot()
        }
        return loop
    }
}
