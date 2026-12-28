import Charts
import SwiftUI

struct StatisticsPage: View {
    @Environment(\.appModel) private var model
    @State private var anchor = Date.now
    private var span: Statistics.Span { model.windows.navigation.span }

    var body: some View {
        _ = model.history.revision
        @Bindable var navigation = model.windows.navigation
        let calendar = Calendar.current
        let interval = Statistics.interval(of: span, containing: anchor, calendar: calendar)
        let previous = Statistics.previousInterval(of: span, before: interval, calendar: calendar)
        let numbers = Statistics(span: span, containing: anchor, sessions: model.history.sessions(from: previous.start, to: interval.end), now: .now, calendar: calendar)
        let totals = model.history.dailyTotals(calendar: calendar)
        let streak = Streak(days: totals.keys, today: .now, calendar: calendar)
        let isLatest = interval.end > .now

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Tile(label: "Focus time", value: DurationFormat.short(numbers.total), trend: numbers.trend, comparedWith: isLatest ? "same point last \(span.rawValue)" : "the \(span.rawValue) before")
                    Tile(label: "Sessions", value: "\(numbers.sessions)", detail: numbers.sessions == numbers.completed ? nil : "\(numbers.completed) finished")
                    if span != .day { Tile(label: "Per active day", value: DurationFormat.short(numbers.averagePerActiveDay), detail: numbers.activeDays == 1 ? "1 day" : "\(numbers.activeDays) days") }
                    Tile(label: "Streak", value: streak.current == 1 ? "1 day" : "\(streak.current) days", detail: "Best \(streak.best)")
                }
                Card {
                    FocusChart(numbers: numbers, categories: model.history.categories, goal: TimeInterval(model.settings.prefs.dailyGoalMinutes * 60))
                }
                if span == .year { Card(title: "Every day") { Heatmap(interval: interval, totals: totals) } }
                HStack(alignment: .top, spacing: 12) {
                    Card(title: "Categories") { Breakdown(numbers: numbers, categories: model.history.categories) }
                    if span != .day { Card(title: "Time of day") { HoursChart(hours: numbers.hours, best: numbers.bestHour) } }
                }
            }
            .padding(20)
        }
        .overlay {
            if totals.isEmpty { ContentUnavailableView("Nothing to Show Yet", systemImage: "chart.bar", description: Text("Your focus time adds up here after your first session.")).background(.background) }
        }
        .onChange(of: navigation.today) { before, _ in if interval.contains(before) { anchor = .now } }
        .navigationTitle(title(interval))
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Span", selection: $navigation.span) { ForEach(Statistics.Span.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            }
            ToolbarItem {
                ControlGroup {
                    Button("Previous", systemImage: "chevron.left") { move(-1) }
                    Button("Now") { anchor = .now }.disabled(isLatest)
                    Button("Next", systemImage: "chevron.right") { move(1) }.disabled(isLatest)
                }
            }
        }
    }

    private func move(_ step: Int) { anchor = Calendar.current.date(byAdding: span.component, value: step, to: anchor) ?? anchor }

    private func title(_ interval: DateInterval) -> String {
        switch span {
        case .day: interval.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case .week: (interval.start..<(interval.end - 1)).formatted(.interval.day().month(.abbreviated))
        case .month: interval.start.formatted(.dateTime.month(.wide).year())
        case .year: interval.start.formatted(.dateTime.year())
        }
    }
}

private struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.headline) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.primary.opacity(0.04), in: .rect(cornerRadius: 14))
    }
}

private struct Tile: View {
    let label: String
    let value: String
    var trend: Double?
    var comparedWith = ""
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Group {
                if let trend {
                    let change = trend.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))
                    Label(change, systemImage: trend > 0.005 ? "arrow.up.right" : trend < -0.005 ? "arrow.down.right" : "equal")
                        .help("Compared with \(comparedWith)").accessibilityLabel("\(change) compared with \(comparedWith)")
                } else { Text(detail ?? " ") }
            }
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.04), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

/// Focus time per hour, day or month, stacked by category.
private struct FocusChart: View {
    let numbers: Statistics
    let categories: [Category]
    let goal: TimeInterval
    @Environment(\.colorScheme) private var scheme
    @State private var hovered: Date?
    private let height: CGFloat = 220

    private struct Segment: Identifiable { var id: String; var date: Date; var color: Color; var from: Double; var to: Double; var isTop: Bool }

    var body: some View {
        let calendar = Calendar.current
        let unit = numbers.span.bucket
        let bars = Dictionary(grouping: numbers.buckets, by: \.date)
        let tallest = bars.values.map { $0.reduce(0) { $0 + $1.seconds } }.max() ?? 0
        let showsGoal = goal > 0 && (numbers.span == .week || numbers.span == .month)
        let scale = Self.scale(for: max(tallest, showsGoal ? goal : 0, numbers.span == .day ? 1800 : 3600))

        Chart {
            ForEach(segments(bars, gap: scale.top * 2 / height)) { segment in
                BarMark(x: .value("When", segment.date, unit: unit), yStart: .value("From", segment.from), yEnd: .value("To", segment.to), width: .fixed(barWidth))
                    .foregroundStyle(segment.color.opacity(hovered == nil || hovered == segment.date ? 1 : 0.4))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: segment.isTop ? 4 : 0, topTrailingRadius: segment.isTop ? 4 : 0))
            }
            if showsGoal {
                RuleMark(y: .value("Goal", goal))
                    .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))      // plain .secondary would be a tint of the accent colour here
                    .annotation(position: .top, alignment: .trailing, spacing: 2) { Text("Goal \(DurationFormat.short(goal))").font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .chartXScale(domain: numbers.interval.start...numbers.interval.end)
        .chartYScale(domain: 0...scale.top)
        .chartYAxis {
            AxisMarks(position: .leading, values: scale.ticks) { mark in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                AxisValueLabel { if let seconds = mark.as(Double.self) { Text(seconds == 0 ? "0" : DurationFormat.short(seconds)).monospacedDigit() } }
            }
        }
        .chartXAxis {
            switch numbers.span {
            case .day: AxisMarks(values: .stride(by: .hour, count: 3)) { AxisValueLabel(format: .dateTime.hour()) }
            case .week: AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
            // "Centered" would centre over all five days and end up under the wrong bar, so these sit at noon of their own day.
            case .month: AxisMarks(values: stride(from: 0, to: 31, by: 5).compactMap { calendar.date(byAdding: DateComponents(day: $0, hour: 12), to: numbers.interval.start) }.filter(numbers.interval.contains)) { AxisValueLabel(format: .dateTime.day(), anchor: .top) }
            case .year: AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.narrow), centered: true) }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { area in
                let plot = proxy.plotFrame.map { area[$0] } ?? .zero
                let (left, room) = (plot.minX, area.size.width)
                Rectangle().fill(.clear).contentShape(.rect)
                    .onContinuousHover { phase in
                        guard case .active(let point) = phase, let date: Date = proxy.value(atX: point.x - plot.minX) else { return hovered = nil }
                        let start = calendar.dateInterval(of: unit, for: date)?.start
                        hovered = start.flatMap { bars[$0] == nil ? nil : $0 }
                    }
                if let hovered, let parts = bars[hovered], let x = proxy.position(forX: calendar.dateInterval(of: unit, for: hovered).map { $0.start + $0.duration / 2 } ?? hovered) {
                    tooltip(hovered, parts).fixedSize()
                        .alignmentGuide(.leading) { size in -min(max(left + x - size.width / 2, 0), room - size.width) }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: height)
        .overlay { if numbers.buckets.isEmpty { Text("No focus time in this \(numbers.span.rawValue)").foregroundStyle(.secondary) } }
    }

    private var barWidth: CGFloat { numbers.span == .month ? 12 : numbers.span == .day ? 14 : 24 }

    /// Stacks the categories by hand to leave a 2 point gap between them.
    private func segments(_ bars: [Date: [Statistics.Bucket]], gap: Double) -> [Segment] {
        bars.flatMap { date, parts in
            var base = 0.0
            return parts.enumerated().map { index, part in
                let from = index == 0 ? 0 : min(base + gap, base + part.seconds)
                base += part.seconds
                return Segment(id: part.id, date: date, color: color(part.categoryID), from: from, to: base, isTop: index == parts.count - 1)
            }
        }
    }

    private func color(_ id: UUID?) -> Color { chartFill(categories.first { $0.id == id }?.color.color ?? .orange, scheme) }

    private func tooltip(_ date: Date, _ parts: [Statistics.Bucket]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 14) {
                Text(label(date)).foregroundStyle(.secondary)
                Spacer()
                Text(DurationFormat.short(parts.reduce(0) { $0 + $1.seconds })).fontWeight(.semibold)
            }
            if parts.count > 1 || parts.first?.categoryID != nil {
                ForEach(parts) { part in
                    HStack(spacing: 6) {
                        Circle().fill(color(part.categoryID)).frame(width: 7, height: 7)
                        Text(categories.name(of: part.categoryID))
                        Spacer(minLength: 14)
                        Text(DurationFormat.short(part.seconds))
                    }
                }
            }
        }
        .font(.caption).monospacedDigit()
        .padding(10)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private func label(_ date: Date) -> String {
        switch numbers.span {
        case .day: "\(date.formatted(.dateTime.hour())) – \((date + 3600).formatted(.dateTime.hour()))"
        case .week, .month: date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .year: date.formatted(.dateTime.month(.wide))
        }
    }

    /// Round steps: 10 or 15 minutes up to whole hours, with three to five lines.
    static func scale(for most: TimeInterval) -> (top: Double, ticks: [Double]) {
        let steps: [Double] = [600, 900, 1800, 3600, 7200, 3 * 3600, 5 * 3600, 10 * 3600, 20 * 3600, 25 * 3600, 50 * 3600, 100 * 3600]
        let step = steps.first { most / $0 <= 4.5 } ?? (most / 4).rounded(.up)
        let count = max(1, (most * 1.02 / step).rounded(.up))
        return (step * count, (0...Int(count)).map { Double($0) * step })
    }
}

private extension [Category] {
    func name(of id: UUID?) -> String { first { $0.id == id }?.name ?? "No category" }
}

/// Doubles as the chart's legend and as its numbers in text.
private struct Breakdown: View {
    let numbers: Statistics
    let categories: [Category]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if numbers.shares.isEmpty { Text("No focus time").foregroundStyle(.secondary) }
            ForEach(numbers.shares) { share in
                let color = chartFill(categories.first { $0.id == share.categoryID }?.color.color ?? .orange, scheme)
                let part = numbers.total > 0 ? share.seconds / numbers.total : 0
                VStack(spacing: 5) {
                    HStack(spacing: 8) {
                        Circle().fill(color).frame(width: 9, height: 9)
                        Text(categories.name(of: share.categoryID)).lineLimit(1)
                        Spacer()
                        Text(part.formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(.secondary)
                        Text(DurationFormat.short(share.seconds)).frame(width: 64, alignment: .trailing)
                    }
                    .monospacedDigit()
                    ShareBar(value: part, color: color)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// When focus happens, with the best hour picked out.
private struct HoursChart: View {
    let hours: [TimeInterval]
    let best: Int?
    @Environment(\.colorScheme) private var scheme
    @State private var hovered: Int?

    var body: some View {
        let shown = hovered ?? best
        VStack(alignment: .leading, spacing: 8) {
            Text(shown.map { "\(range($0)): \(DurationFormat.short(hours[$0]))" } ?? "No focus time").foregroundStyle(.secondary).monospacedDigit()
            Chart(Array(hours.enumerated()), id: \.offset) { hour, seconds in
                BarMark(x: .value("Hour", hour), y: .value("Focus time", seconds), width: .fixed(7))
                    .foregroundStyle(hour == shown ? chartFill(.orange, scheme) : Color.primary.opacity(0.18))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            .chartXScale(domain: -0.7...23.7)
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks(values: [0, 6, 12, 18]) { mark in AxisValueLabel { if let hour = mark.as(Int.self) { Text(name(hour)) } } } }
            .chartOverlay { proxy in
                Rectangle().fill(.clear).contentShape(.rect).onContinuousHover { phase in
                    guard case .active(let point) = phase, let value: Double = proxy.value(atX: point.x) else { return hovered = nil }
                    hovered = min(23, max(0, Int(value.rounded())))
                }
            }
            .frame(height: 110)
        }
    }

    private func name(_ hour: Int) -> String { (Calendar.current.date(bySettingHour: hour % 24, minute: 0, second: 0, of: .now) ?? .now).formatted(.dateTime.hour()) }
    private func range(_ hour: Int) -> String { "\(name(hour)) – \(name(hour + 1))" }
}

/// A square per day, darker with more focus time.
private struct Heatmap: View {
    let interval: DateInterval
    let totals: [Date: TimeInterval]
    @Environment(\.colorScheme) private var scheme
    @State private var hovered: Date?
    private let gap: CGFloat = 2

    var body: some View {
        let calendar = Calendar.current
        let first = calendar.dateInterval(of: .weekOfYear, for: interval.start)?.start ?? interval.start
        let weeks = (calendar.dateComponents([.day], from: first, to: interval.end).day ?? 371) / 7 + 1
        let most = totals.filter { interval.contains($0.key) }.values.max() ?? 0

        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { area in
                let cell = (area.size.width + gap) / CGFloat(weeks)
                Canvas { context, _ in
                    var day = interval.start
                    while day < interval.end {
                        let offset = calendar.dateComponents([.day], from: first, to: day).day ?? 0
                        let box = CGRect(x: CGFloat(offset / 7) * cell, y: CGFloat(offset % 7) * cell, width: cell - gap, height: cell - gap)
                        let level = Self.level(totals[day] ?? 0, most: most)
                        context.fill(Path(roundedRect: box, cornerRadius: 2.5), with: level == 0 ? .style(.primary.opacity(0.07)) : .color(shade(level)))
                        day = calendar.date(byAdding: .day, value: 1, to: day) ?? interval.end
                    }
                }
                .onContinuousHover { phase in
                    guard case .active(let point) = phase else { return hovered = nil }
                    let offset = Int(point.x / cell) * 7 + min(6, max(0, Int(point.y / cell)))
                    hovered = calendar.date(byAdding: .day, value: offset, to: first).flatMap { $0 >= interval.start && $0 < interval.end ? $0 : nil }
                }
            }
            .aspectRatio(CGFloat(weeks) / 7, contentMode: .fit)
            HStack(spacing: 5) {
                Text(hovered.map { "\($0.formatted(.dateTime.weekday(.wide).day().month(.wide))): \(DurationFormat.short(totals[$0] ?? 0))" } ?? "Point at a day to see it").foregroundStyle(.secondary)
                Spacer()
                Text("Less").foregroundStyle(.secondary)
                ForEach(0..<5) { level in RoundedRectangle(cornerRadius: 2.5).fill(level == 0 ? AnyShapeStyle(.primary.opacity(0.07)) : AnyShapeStyle(shade(level))).frame(width: 11, height: 11) }
                Text("More").foregroundStyle(.secondary)
            }
            .font(.caption).monospacedDigit()
        }
        .accessibilityElement()
        .accessibilityLabel("Focus time for every day of the year. Busiest day: \(DurationFormat.short(most)).")
    }

    private func shade(_ level: Int) -> Color { chartFill(.orange, scheme).opacity([0, 0.3, 0.52, 0.76, 1][level]) }

    static func level(_ seconds: TimeInterval, most: TimeInterval) -> Int {
        guard seconds > 0, most > 0 else { return 0 }
        return min(4, Int(seconds / most * 4) + 1)
    }
}
