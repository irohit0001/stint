import SwiftUI

/// A day against the daily goal, as small as it gets, for the menu bar.
struct DayLine: View {
    let day: Date
    let open: () -> Void
    @Environment(\.appModel) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let log = model.log(of: day), goal = TimeInterval(model.settings.prefs.dailyGoalMinutes * 60)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                DayTotal(log: log, goal: goal, isToday: true).font(.subheadline).monospacedDigit()
                SplitBar(pieces: model.pieces(of: log, scheme), whole: goal, height: 5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .checked("line")
        .help("Show the log in Stint")
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the log in Stint")
    }
}

/// A day against the daily goal, with a colour and a name for each category. A click opens its log.
struct DaySummary: View {
    let day: Date
    @Environment(\.appModel) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var isHovering = false

    var body: some View {
        @Bindable var navigation = model.windows.navigation
        let log = model.log(of: day), goal = TimeInterval(model.settings.prefs.dailyGoalMinutes * 60)
        Button { navigation.showsLog.toggle() } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    DayTotal(log: log, goal: goal, isToday: day == navigation.today)
                    Spacer()
                    Text(log.count == 1 ? "1 session" : "\(log.count) sessions").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .font(.subheadline).monospacedDigit()
                SplitBar(pieces: model.pieces(of: log, scheme), whole: goal)
                if !log.focus.isEmpty { ViewThatFits(in: .horizontal) { ForEach((1...min(5, log.focus.count)).reversed(), id: \.self) { legend(log.focus, showing: $0) } } }
            }
            .padding(8)
            .background(.primary.opacity(isHovering || navigation.showsLog ? 0.06 : 0), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-8)
        .checked("bar")
        .onHover { isHovering = $0 }
        .help("Show the log by category")
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the log by category")
        .popover(isPresented: $navigation.showsLog, arrowEdge: .bottom) { DayLogView(day: day, close: { navigation.showsLog = false }) }
    }

    /// The largest ones where there isn't room for all, still in the order of the bar.
    private func legend(_ parts: [DayLog.Part], showing count: Int) -> some View {
        let largest = Set(parts.sorted { $0.seconds > $1.seconds }.prefix(count).map(\.id))
        return HStack(spacing: 12) {
            ForEach(parts.filter { largest.contains($0.id) }) { part in
                HStack(spacing: 5) {
                    Circle().fill(model.color(of: part.kind, scheme)).frame(width: 7, height: 7)
                    Text("\(model.name(of: part.kind)) \(Text(DurationFormat.short(part.seconds)).foregroundStyle(.secondary))")
                }
            }
            if parts.count > count { Text("+\(parts.count - count)").foregroundStyle(.secondary) }
        }
        .font(.caption).monospacedDigit().lineLimit(1).fixedSize()
    }
}

/// "14m of 7h today", with a tick once the goal is reached.
private struct DayTotal: View {
    let log: DayLog
    let goal: TimeInterval
    let isToday: Bool

    var body: some View {
        let rest = [goal > 0 ? "of \(DurationFormat.short(goal))" : "of focus", isToday ? "today" : ""].filter { !$0.isEmpty }.joined(separator: " ")
        HStack(spacing: 5) {
            Text("\(Text(DurationFormat.short(log.total)).fontWeight(.semibold)) \(Text(rest).foregroundStyle(.secondary))")
            if goal > 0, log.total >= goal { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Goal reached") }
        }
    }
}

/// Everything that was logged on one day: a part for each category, or all of it in the order it happened.
struct DayLogView: View {
    let day: Date
    let close: () -> Void
    @Environment(\.appModel) private var model
    @Environment(\.colorScheme) private var scheme
    @AppStorage("logInOrder", store: Paths.defaults) private var isInOrder = false

    var body: some View {
        let log = model.log(of: day), goal = TimeInterval(model.settings.prefs.dailyGoalMinutes * 60), isToday = day == model.windows.navigation.today
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(isToday ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.headline)
                Spacer()
                DayTotal(log: log, goal: goal, isToday: false).font(.subheadline).monospacedDigit()
            }
            SplitBar(pieces: model.pieces(of: log, scheme), whole: goal, height: 10)
            if log.sessions.isEmpty {
                Text("Nothing logged yet. Sessions and breaks of a minute or more show up here.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            } else {
                Picker("Arrange", selection: $isInOrder) {
                    Text("By Category").tag(false)
                    Text("In Order").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                .checked("arrange")
                ViewThatFits(in: .vertical) {
                    entries(log)
                    ScrollView { entries(log) }.scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxHeight: 420)
            }
            Divider()
            HStack {
                Button("Open Day") { close(); model.windows.navigation.day = day; model.windows.showMain(.day) }
                Spacer()
                Button("Goal & Categories") { close(); model.windows.showMain(.goals) }
            }
            .buttonStyle(.link).font(.subheadline)
        }
        .padding(16)
        .frame(width: 330)
        .background { Rectangle().fill(.background.opacity(0.72)).ignoresSafeArea() }      // the blue button behind it would shine through
        .looksActiveInTests()
    }

    @ViewBuilder private func entries(_ log: DayLog) -> some View {
        if isInOrder {
            VStack(alignment: .leading, spacing: 7) { ForEach(log.sessions) { entry($0, showsKind: true) } }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                let parts = log.focus + (log.breaks.map { [$0] } ?? []), longest = parts.map(\.seconds).max() ?? 1
                ForEach(parts) { part in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            mark(part.kind)
                            Text(model.name(of: part.kind)).fontWeight(.semibold).lineLimit(1)
                            Spacer()
                            Text(DurationFormat.short(part.seconds)).fontWeight(.semibold)
                        }
                        // All on one scale, so that the bars can be compared.
                        ShareBar(value: part.seconds / longest, color: model.color(of: part.kind, scheme))
                        ForEach(part.sessions) { entry($0, showsKind: false) }
                    }
                    .monospacedDigit()
                }
            }
        }
    }

    private func entry(_ session: Session, showsKind: Bool) -> some View {
        let kind = session.phase.isBreak ? .breaks : DayLog.Part.Kind.focus(model.history.category(session.categoryID)?.id)
        let name = session.phase.isBreak ? session.phaseName : !session.title.isEmpty ? session.title : showsKind ? model.name(of: kind) : "Focus"
        return HStack(spacing: 7) {
            if showsKind { mark(kind) }
            Text("\(session.start.formatted(date: .omitted, time: .shortened)) – \(session.end.formatted(date: .omitted, time: .shortened))").foregroundStyle(.secondary).fixedSize()
            Text(name).lineLimit(1).help(name)
            Spacer(minLength: 4)
            Text(DurationFormat.short(session.active)).foregroundStyle(.secondary).fixedSize()
        }
        .font(.subheadline).monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func mark(_ kind: DayLog.Part.Kind) -> some View {
        if kind == .breaks { Image(systemName: "cup.and.saucer.fill").font(.system(size: 8)).foregroundStyle(.secondary).frame(width: 9) } else {
            Circle().fill(model.color(of: kind, scheme)).frame(width: 9, height: 9)
        }
    }
}

extension AppModel {
    func log(of day: Date) -> DayLog {
        _ = history.revision
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day + 86_400
        return DayLog(history.sessions(from: day, to: end, focusOnly: false), categories: history.categories)
    }

    func name(of kind: DayLog.Part.Kind) -> String {
        switch kind {
        case .focus(let id): history.category(id)?.name ?? "No category"
        case .breaks: "Breaks"
        }
    }

    func color(of kind: DayLog.Part.Kind, _ scheme: ColorScheme) -> Color {
        switch kind {
        case .focus(let id): chartFill(history.category(id)?.color.color ?? .orange, scheme)
        case .breaks: .gray
        }
    }

    func pieces(of log: DayLog, _ scheme: ColorScheme) -> [SplitBar.Piece] { log.focus.map { .init(id: $0.kind, value: $0.seconds, color: color(of: $0.kind, scheme)) } }
}
