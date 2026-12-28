import CoreGraphics
import Foundation

/// The one timer behind the whole cycle. Strict, so App Nap cannot delay the end of a session,
/// and on wall-clock time, so sleep cannot either.
final class WakeTimer {
    private var source: (any DispatchSourceTimer)?

    func set(_ date: Date?, _ fire: @escaping () -> Void) {
        source?.cancel()
        source = nil
        guard let date else { return }
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(wallDeadline: .now() + max(0, date.timeIntervalSinceNow), leeway: .milliseconds(50))
        timer.setEventHandler { MainActor.assumeIsolated(fire) }
        timer.resume()
        source = timer
    }
}

/// Facts about the Mac that the timer asks for.
enum Machine {
    static func idleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Whether the lock screen is up. The key is only there while it is.
    static var isLocked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    /// Different on every Mac.
    static func hardwareID() -> String {
        var id: [UInt8] = Array(repeating: 0, count: 16), patience = timespec(tv_sec: 1, tv_nsec: 0)
        return gethostuuid(&id, &patience) == 0 ? id.map { String(format: "%02X", $0) }.joined() : ""
    }

    static func bootTime() -> Date {
        var time = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return .distantPast }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }
}
