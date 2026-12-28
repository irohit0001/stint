import AVFoundation
import Observation

/// Plays the sound for "time is up", with the ringtones and alert sounds that come with macOS.
@Observable final class Ringer {
    /// The first is what the Clock app uses for its timers.
    static let ringtones = ["Radial", "Chimes", "Daybreak", "Harp", "Marimba", "Radar", "Reflection", "Ripples", "Silk", "Twinkle", "Waves", "Xylophone"]
    static let shortSounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]

    /// Ringing until someone answers, rather than playing once.
    private(set) var isRinging = false
    @ObservationIgnored private(set) var player: AVAudioPlayer?
    @ObservationIgnored private var ending: Task<Void, Never>?

    /// Once, or for a minute unless stopped.
    func play(_ name: String, volume: Double, ringing: Bool) {
        stop()
        guard !name.isEmpty, let player = Self.file(name).flatMap({ try? AVAudioPlayer(contentsOf: $0) }) else { return }
        let isShort = player.duration < 2.5
        player.volume = Float(volume)
        player.numberOfLoops = isShort ? 0 : -1
        player.play()
        self.player = player
        isRinging = ringing
        ending = Task { [weak self] in
            // A short sound every few seconds, a ringtone as one loop.
            for turn in 0..<(ringing ? 20 : 2) {
                if isShort, turn > 0, ringing { player.play() }
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
            }
            player.setVolume(0, fadeDuration: 0.6)
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { self?.stop() }
        }
    }

    func stop() {
        ending?.cancel()
        ending = nil
        player?.stop()
        player = nil      // gives the audio hardware back
        if isRinging { isRinging = false }
    }

    static func file(_ name: String) -> URL? {
        let tones = "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/Ringtones/"
        // Several come in a version made to loop. If a macOS update moves them, there is always Glass.
        return [tones + name + "-EncoreInfinitum.m4r", tones + name + ".m4r", "/System/Library/Sounds/\(name).aiff", "/System/Library/Sounds/Glass.aiff"]
            .first { FileManager.default.fileExists(atPath: $0) }.map { URL(filePath: $0) }
    }
}
