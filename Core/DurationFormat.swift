import Foundation

nonisolated enum DurationFormat {
    /// 25:00, 1:05:09. Rounds up, so a fresh 25 minute timer reads 25:00 and hits 0:00 exactly at the end.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? "\(h):\(pad(m)):\(pad(s))" : "\(m):\(pad(s))"
    }

    /// Time past the end: +0:42. Rounds down, since it counts up.
    static func over(_ seconds: TimeInterval) -> String { "+" + clock(max(0, seconds).rounded(.down)) }

    /// 25m, 1h 5m, 40s.
    static func short(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total > 0, total < 60 { return "\(total)s" }
        let minutes = Int((Double(total) / 60).rounded())
        let (h, m) = (minutes / 60, minutes % 60)
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    private static func pad(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
}
