import Foundation

/// Totals for one day, week, month or year of focus sessions. Pure arithmetic on what it is given.
nonisolated struct Statistics: Equatable, Sendable {
    enum Span: String, CaseIterable, Sendable, Hashable {
        case day, week, month, year

        var name: String { rawValue.capitalized }

        var component: Calendar.Component {
            switch self {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            case .year: .year
            }
        }

        /// What one bar in the chart covers.
        var bucket: Calendar.Component {
            switch self {
            case .day: .hour
            case .week, .month: .day
            case .year: .month
            }
        }
    }

    struct Bucket: Identifiable, Equatable, Sendable {
        var date: Date
        var categoryID: UUID?
        var seconds: TimeInterval
        var id: String { "\(date.timeIntervalSince1970)|\(categoryID?.uuidString ?? "")" }
    }

    struct Share: Identifiable, Equatable, Sendable {
        var categoryID: UUID?
        var seconds: TimeInterval
        var id: String { categoryID?.uuidString ?? "" }
    }

    var span: Span
    var interval: DateInterval
    var total: TimeInterval
    var sessions: Int
    var completed: Int
    /// Days in the span with any focus time.
    var activeDays: Int
    /// The same stretch of the span before, for the trend.
    var previousTotal: TimeInterval
    var buckets: [Bucket]
    var shares: [Share]
    /// Seconds focused in each hour of the day, 0 to 23.
    var hours: [TimeInterval]

    var averagePerActiveDay: TimeInterval { activeDays > 0 ? total / Double(activeDays) : 0 }

    /// Change against the span before: 0.25 is a quarter more. Nil when there is nothing to compare with.
    var trend: Double? { previousTotal > 0 ? total / previousTotal - 1 : nil }

    /// The hour with the most focus time.
    var bestHour: Int? {
        guard let most = hours.max(), most > 0 else { return nil }
        return hours.firstIndex(of: most)
    }

    static func interval(of span: Span, containing date: Date, calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: span.component, for: date) ?? DateInterval(start: date, duration: 0)
    }

    static func previousInterval(of span: Span, before interval: DateInterval, calendar: Calendar) -> DateInterval {
        let date = calendar.date(byAdding: span.component, value: -1, to: interval.start) ?? interval.start
        return Self.interval(of: span, containing: date, calendar: calendar)
    }

    /// - Parameters:
    ///   - sessions: focus sessions that start inside the span or the one before it. Others are ignored.
    ///   - now: a span still in progress is compared with the same stretch of the one before,
    ///     so Tuesday is not measured against a whole week.
    init(span: Span, containing date: Date, sessions all: [Session], now: Date, calendar: Calendar) {
        self.span = span
        let interval = Self.interval(of: span, containing: date, calendar: calendar)
        let previous = Self.previousInterval(of: span, before: interval, calendar: calendar)
        self.interval = interval

        let focus = all.filter { $0.phase == .focus && !$0.deleted }
        let current = focus.filter { $0.start >= interval.start && $0.start < interval.end }
        total = current.reduce(0) { $0 + $1.active }
        sessions = current.count
        completed = current.count { $0.completed }
        activeDays = Set(current.map { calendar.startOfDay(for: $0.start) }).count

        let inProgress = now >= interval.start && now < interval.end
        let cutoff = inProgress ? min(previous.end, previous.start + now.timeIntervalSince(interval.start)) : previous.end
        previousTotal = focus.filter { $0.start >= previous.start && $0.start < cutoff }.reduce(0) { $0 + $1.active }

        var byBucket: [Date: [UUID?: TimeInterval]] = [:]
        var byCategory: [UUID?: TimeInterval] = [:]
        var byHour = [TimeInterval](repeating: 0, count: 24)
        for session in current {
            byCategory[session.categoryID, default: 0] += session.active
            let pieces = Self.hourly(session, calendar: calendar)
            for (hour, seconds) in pieces { byHour[calendar.component(.hour, from: hour)] += seconds }
            if span == .day {
                // Work past midnight stays with the day it began on.
                for (hour, seconds) in pieces { byBucket[min(hour, interval.end - 3600), default: [:]][session.categoryID, default: 0] += seconds }
            } else {
                let start = calendar.dateInterval(of: span.bucket, for: session.start)?.start ?? session.start
                byBucket[start, default: [:]][session.categoryID, default: 0] += session.active
            }
        }
        hours = byHour
        shares = byCategory.map { Share(categoryID: $0, seconds: $1) }.sorted { ($0.seconds, $1.id) > ($1.seconds, $0.id) }
        // Same category order in every bar, biggest at the bottom.
        let rank = Dictionary(uniqueKeysWithValues: shares.enumerated().map { ($1.categoryID, $0) })
        buckets = byBucket.flatMap { date, parts in parts.map { Bucket(date: date, categoryID: $0, seconds: $1) } }
            .sorted { ($0.date, rank[$0.categoryID] ?? 0) < ($1.date, rank[$1.categoryID] ?? 0) }
    }

    /// Splits a session over the clock hours it touched, in proportion to the time spent in each.
    static func hourly(_ session: Session, calendar: Calendar) -> [(hour: Date, seconds: TimeInterval)] {
        let stretches = session.stretches(), length = stretches.reduce(0) { $0 + $1.duration }
        guard length > 0 else { return [] }
        var pieces: [(Date, TimeInterval)] = []
        for stretch in stretches {
            var cursor = stretch.start
            while cursor < stretch.end {
                guard let hour = calendar.dateInterval(of: .hour, for: cursor), hour.end > cursor else { break }
                let stop = min(hour.end, stretch.end)
                pieces.append((hour.start, session.active * stop.timeIntervalSince(cursor) / length))
                cursor = stop
            }
        }
        return pieces
    }
}

/// Days in a row with focus time.
nonisolated struct Streak: Equatable, Sendable {
    var current = 0
    var best = 0

    /// - Parameter days: the start of each day that has any focus time.
    init(days: some Sequence<Date>, today: Date, calendar: Calendar) {
        let sorted = Set(days.map { calendar.startOfDay(for: $0) }).sorted()
        var run = 0
        var last: Date?
        for day in sorted {
            let follows = last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } == day
            run = follows ? run + 1 : 1
            best = max(best, run)
            last = day
        }
        // Today still counts as open: yesterday's streak is not lost until today is over.
        let start = calendar.startOfDay(for: today)
        if let last, last == start || calendar.date(byAdding: .day, value: 1, to: last) == start { current = run }
    }
}
