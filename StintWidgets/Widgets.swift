import AppIntents
import SwiftUI
import WidgetKit

@main struct StintWidgets: WidgetBundle {
    var body: some Widget {
        TimerWidget()
        TodayWidget()
        TimerControl()
    }
}

nonisolated struct Entry: TimelineEntry {
    var date: Date
    var snapshot: Snapshot
}

/// The app says when something changes. In between, a widget only needs the end of the phase and midnight.
nonisolated struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, snapshot: (context.isPreview ? nil : Snapshot.read()?.current(at: .now)) ?? .sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date.now, snapshot = Snapshot.read() ?? Snapshot(), calendar = Calendar.current
        let midnight = calendar.dateInterval(of: .day, for: now)?.end ?? now + 86_400
        var dates = [now]
        if snapshot.status == .running, let end = snapshot.endsAt, end > now, end < midnight { dates.append(end) }
        completion(Timeline(entries: dates.map { Entry(date: $0, snapshot: snapshot.current(at: $0)) }, policy: .after(midnight)))
    }
}

nonisolated extension Snapshot {
    static var sample: Snapshot {
        let today = Calendar.current.startOfDay(for: .now)
        let week = [95.0, 150, 60, 125, 175, 40, 100].enumerated().map { Day(date: today - Double(6 - $0.offset) * 86_400, seconds: $0.element * 60) }
        return Snapshot(phase: .focus, status: .running, title: "Write the report", color: .blue, planned: 1500, remaining: 1044, endsAt: .now + 1044,
                        day: today, todaySeconds: 6000, todaySessions: 4, goalSeconds: 7200, streak: 6, week: week)
    }
}

// MARK: Timer

struct TimerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.stint.timer", provider: Provider()) { TimerWidgetView(entry: $0) }
            .configurationDisplayName("Timer")
            .description("Your session, with buttons to start, pause and skip.")
            .supportedFamilies([.systemSmall])
    }
}

struct TimerWidgetView: View {
    let entry: Entry

    var body: some View {
        let snapshot = entry.snapshot, tint = snapshot.phase.tint(snapshot.color)
        let end = snapshot.endsAt ?? entry.date
        let isOver = snapshot.status == .overtime || (snapshot.status == .running && snapshot.since == nil && entry.date >= end)
        let isRunning = snapshot.status == .running && !isOver
        let isOpenEnded = snapshot.planned == TimerEngine.noEnd
        let endsBreak = isRunning && isOpenEnded && snapshot.phase.isBreak

        VStack(alignment: .leading, spacing: 0) {
            Label(snapshot.phase.name(isOpenEnded: isOpenEnded), systemImage: snapshot.phase.symbol).font(.caption.weight(.semibold)).foregroundStyle(tint).widgetAccentable()
            Spacer(minLength: 4)
            Group {
                if isOver { Text("+\(end, style: .timer)") } else if isRunning, let since = snapshot.since { Text(since, style: .timer) } else if isRunning { Text(timerInterval: entry.date...end, countsDown: true) } else { Text(DurationFormat.clock(snapshot.remaining)) }
            }
            .font(.system(size: 38, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityLabel(isOver ? "Time's up" : isOpenEnded ? "Time so far" : "Time left")
            Text(isOver ? "Time's up" : snapshot.status == .paused ? "Paused" : snapshot.phase == .focus && !snapshot.title.isEmpty ? snapshot.title : isRunning ? isOpenEnded ? "No time limit" : "Until \(end.formatted(date: .omitted, time: .shortened))" : "Ready")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                Button(intent: ToggleTimer()) { Image(systemName: endsBreak ? "stop.fill" : isRunning ? "pause.fill" : isOver ? "forward.end.fill" : "play.fill").frame(maxWidth: .infinity) }
                    .tint(tint).accessibilityLabel(endsBreak ? "End break" : isRunning ? "Pause" : isOver ? "Next" : "Start")
                if isRunning || snapshot.status == .paused {
                    Button(intent: SkipPhase()) { Image(systemName: "forward.end.fill").frame(maxWidth: .infinity) }.accessibilityLabel("Skip")
                }
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
        .widgetURL(URL(string: "stint://show/timer"))
    }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.stint.today", provider: Provider()) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Today")
            .description("Focus time against your goal, your streak and the last seven days.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodayWidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snapshot = entry.snapshot
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Focus today").font(.caption.weight(.semibold)).foregroundStyle(.orange).widgetAccentable()
                    Spacer(minLength: 2)
                    if snapshot.streak > 1 {
                        Label("\(snapshot.streak)", systemImage: "flame").font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon).accessibilityLabel("Streak: \(snapshot.streak) days")
                    }
                }
                Spacer(minLength: 4)
                Text(DurationFormat.short(snapshot.todaySeconds)).font(.system(size: 30, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
                Text(snapshot.goalSeconds > 0 ? "of \(DurationFormat.short(snapshot.goalSeconds))" : " ").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if snapshot.goalSeconds > 0 {
                    GeometryReader { area in
                        let share = min(1, snapshot.todaySeconds / snapshot.goalSeconds)
                        Capsule().fill(.quaternary)
                        if share > 0 { Capsule().fill(share == 1 ? .green : .orange).frame(width: max(6, area.size.width * share)).widgetAccentable() }
                    }
                    .frame(height: 6)
                    Spacer(minLength: 8)
                }
                Text(snapshot.todaySessions == 1 ? "1 session" : "\(snapshot.todaySessions) sessions").font(.caption).foregroundStyle(.secondary)
            }
            if family == .systemMedium { WeekBars(days: snapshot.week, today: entry.date) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
        .widgetURL(URL(string: "stint://show/statistics"))
    }
}

/// Seven plain bars. Swift Charts would cost the widget several times the memory for the same picture.
private struct WeekBars: View {
    let days: [Snapshot.Day]
    let today: Date

    var body: some View {
        let most = max(1, days.map(\.seconds).max() ?? 1)
        HStack(alignment: .bottom, spacing: 7) {
            ForEach(days, id: \.date) { day in
                let isToday = Calendar.current.isDate(day.date, inSameDayAs: today)
                VStack(spacing: 5) {
                    GeometryReader { area in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                                .fill(isToday ? AnyShapeStyle(.orange) : AnyShapeStyle(.orange.opacity(0.4)))
                                .frame(height: day.seconds > 0 ? max(3, area.size.height * day.seconds / most) : 1)
                                .widgetAccentable()
                        }
                    }
                    Text(day.date.formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(isToday ? .primary : .secondary)
                }
                .accessibilityElement()
                .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide))): \(DurationFormat.short(day.seconds))")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Control Center

struct TimerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.stint.control", provider: ControlProvider()) { snapshot in
            ControlWidgetToggle("Focus Timer", isOn: snapshot.status == .running, action: SetTimerRunning()) { isOn in
                let isOver = snapshot.status == .overtime
                Label(isOn ? snapshot.phase.name(isOpenEnded: snapshot.planned == TimerEngine.noEnd) : isOver ? "Time's Up" : snapshot.status == .paused ? "Paused" : "Off", systemImage: isOn ? "timer" : isOver ? "bell" : "pause.circle")
            }
            .tint(.orange)
        }
        .displayName("Focus Timer")
        .description("Starts and pauses your timer.")
    }
}

nonisolated struct ControlProvider: ControlValueProvider {
    var previewValue: Snapshot { .sample }
    func currentValue() async throws -> Snapshot { Snapshot.read() ?? Snapshot() }
}
