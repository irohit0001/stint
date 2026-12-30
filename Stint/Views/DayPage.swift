import SwiftUI

/// One day as a timeline: focus sessions and breaks, with the day's calendar events beside them.
struct DayPage: View {
    @Environment(\.appModel) private var model
    @State private var editing: Session?
    @State private var deleting: Session?
    private let hourHeight: CGFloat = 84

    private var day: Date { model.windows.navigation.day }

    var body: some View {
        _ = (model.history.revision, model.windows.navigation.today)
        let interval = Calendar.current.dateInterval(of: .day, for: day)!
        let sessions = model.history.sessions(from: interval.start, to: interval.end, focusOnly: false)
        let focus = sessions.filter { $0.phase == .focus }
        let events = model.calendar.events(on: interval)
        let hours = Int((interval.duration / 3600).rounded())     // 23 or 25 when the clocks change

        return ScrollViewReader { reader in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    grid(hours, from: interval.start)
                    GeometryReader { area in
                        let left: CGFloat = 64
                        let width = area.size.width - left - 16
                        let half = events.isEmpty ? width : width * 0.55
                        ForEach(sessions) { session in
                            // A long pause leaves a gap, so that lunch doesn't look like work.
                            ForEach(session.stretches(withoutPausesOf: TimerEngine.longPause).filter { $0.start < interval.end }, id: \.start) { part in
                                block(session, part)
                                    .frame(width: session.phase == .focus ? half - 8 : 72, height: height(part.start, min(part.end, interval.end)), alignment: .topLeading)
                                    .offset(x: left, y: y(part.start, in: interval))
                            }
                        }
                        ForEach(Columns.place(events), id: \.item.id) { placed in
                            let column = (width - half) / CGFloat(placed.columns)
                            eventBlock(placed.item)
                                .frame(width: column - 4, height: height(max(placed.item.start, interval.start), min(placed.item.end, interval.end)), alignment: .topLeading)
                                .offset(x: left + half + column * CGFloat(placed.column), y: y(max(placed.item.start, interval.start), in: interval))
                        }
                        if interval.contains(.now) { nowLine.offset(y: y(.now, in: interval)) }
                    }
                }
                .frame(height: CGFloat(hours) * hourHeight + 24)
            }
            .onChange(of: day, initial: true) {
                let first = sessions.last?.start ?? (interval.contains(.now) ? Date.now - 3600 : interval.start + 8 * 3600)
                reader.scrollTo(max(0, Int(first.timeIntervalSince(interval.start) / 3600)), anchor: .top)
            }
        }
        .navigationTitle(Calendar.current.isDateInToday(day) ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .navigationSubtitle(focus.isEmpty ? "No focus sessions" : "\(DurationFormat.short(focus.reduce(0) { $0 + $1.active })) in \(focus.count) \(focus.count == 1 ? "session" : "sessions")")
        .toolbar {
            ToolbarItem {
                ControlGroup {
                    Button("Previous Day", systemImage: "chevron.left") { move(-1) }
                    Button("Today") { model.windows.navigation.day = Calendar.current.startOfDay(for: .now) }.disabled(Calendar.current.isDateInToday(day))
                    Button("Next Day", systemImage: "chevron.right") { move(1) }.disabled(Calendar.current.isDateInToday(day))
                }
            }
            ToolbarSpacer(.fixed)
            ToolbarItem { Button("Add Session", systemImage: "plus") { editing = .blank(on: day, device: model.history.device) } }
        }
        .sheet(item: $editing) { SessionEditor(session: $0) }
        .confirmsDeletion(of: $deleting)
    }

    private func move(_ days: Int) { model.windows.navigation.day = Calendar.current.date(byAdding: .day, value: days, to: day) ?? day }
    private func y(_ date: Date, in day: DateInterval) -> CGFloat { date.timeIntervalSince(day.start) / 3600 * hourHeight + 12 }
    private func height(_ start: Date, _ end: Date) -> CGFloat { max(5, end.timeIntervalSince(start) / 3600 * hourHeight - 2) }

    private func grid(_ hours: Int, from start: Date) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<hours, id: \.self) { hour in
                HStack(alignment: .top, spacing: 8) {
                    Text((start + Double(hour) * 3600).formatted(.dateTime.hour())).font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing).offset(y: -7)
                    VStack { Divider() }
                }
                .frame(height: hourHeight, alignment: .top)
                .id(hour)
            }
        }
        .padding(.top, 12)
    }

    @ViewBuilder private func block(_ session: Session, _ part: DateInterval) -> some View {
        let category = model.history.category(session.categoryID)
        let isWhole = part.start == session.start && part.end == session.end
        let length = DurationFormat.short(isWhole ? session.active : part.duration)
        if session.phase == .focus {
            let color = category?.color.color ?? .orange
            let name = session.title.isEmpty ? category?.name ?? "Focus" : session.title
            Button { editing = session } label: {
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3)
                    if part.duration >= 10 * 60 {
                        Text("\(Text(name).fontWeight(.medium))  \(Text(length).foregroundStyle(.secondary))").font(.caption).lineLimit(1)
                        Spacer(minLength: 0)
                    } else { Spacer(minLength: 0) }
                }
                .padding(.vertical, 2).padding(.leading, 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(color.opacity(0.16), in: .rect(cornerRadius: 5))
                .background(.background, in: .rect(cornerRadius: 5))      // hides the hour line behind it
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .contextMenu { actions(session) }
            .help("\(name), \(part.start.formatted(date: .omitted, time: .shortened)) to \(part.end.formatted(date: .omitted, time: .shortened))")
        } else {
            Button { editing = session } label: {
                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06))
                    .background(.background, in: .rect(cornerRadius: 4))
                    .overlay(alignment: .leading) { if part.duration >= 12 * 60 { Text("Break").font(.caption2).foregroundStyle(.secondary).padding(.leading, 9) } }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .contextMenu { actions(session) }
            .help("\(session.phaseName), \(length)")
            .accessibilityLabel("\(session.phaseName), \(length)")
        }
    }

    @ViewBuilder private func actions(_ session: Session) -> some View {
        Button("Edit…") { editing = session }
        Button("Delete…", role: .destructive) { deleting = session }
    }

    private func eventBlock(_ event: CalendarBridge.Item) -> some View {
        Text(event.title).font(.caption).lineLimit(2).padding(.horizontal, 7).padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: event.color).opacity(0.14), in: .rect(cornerRadius: 5))
            .background(.background, in: .rect(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(nsColor: event.color).opacity(0.35)) }
            .help("\(event.title), \(event.start.formatted(date: .omitted, time: .shortened)) to \(event.end.formatted(date: .omitted, time: .shortened))")
    }

    private var nowLine: some View {
        HStack(spacing: 0) {
            Circle().fill(.red).frame(width: 7, height: 7).padding(.leading, 57)
            Rectangle().fill(.red).frame(height: 1)
        }
        .offset(y: -3.5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Puts events that overlap next to each other.
enum Columns {
    struct Placed { var item: CalendarBridge.Item; var column: Int; var columns: Int }

    static func place(_ items: [CalendarBridge.Item]) -> [Placed] {
        var result: [Placed] = [], group: [Placed] = [], ends: [Date] = []
        func flush() {
            result += group.map { Placed(item: $0.item, column: $0.column, columns: ends.count) }
            group = []
            ends = []
        }
        for item in items.sorted(by: { ($0.start, $1.end) < ($1.start, $0.end) }) {
            if let latest = ends.max(), item.start >= latest { flush() }
            let column = ends.firstIndex { $0 <= item.start } ?? ends.count
            if column == ends.count { ends.append(item.end) } else { ends[column] = item.end }
            group.append(Placed(item: item, column: column, columns: 0))
        }
        flush()
        return result
    }
}

extension Session {
    /// An empty session for work done away from the timer.
    static func blank(on day: Date, device: String) -> Session {
        let isToday = Calendar.current.isDateInToday(day)
        let start = isToday ? Date.now - 25 * 60 : Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        return Session(phase: .focus, start: start, end: start + 25 * 60, active: 25 * 60, planned: 25 * 60, completed: true, updated: .now, device: device)
    }
}
