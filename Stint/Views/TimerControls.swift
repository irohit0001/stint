import SwiftUI

/// Dots for the sessions in this cycle: filled when done, ringed for the one now.
struct CycleDots: View {
    let focus: FocusController
    let total: Int
    let tint: Color

    var body: some View {
        let done = min(focus.engine.finishedInCycle, total)
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < done ? AnyShapeStyle(tint) : AnyShapeStyle(.primary.opacity(0.25)))
                    .overlay { if index == done, focus.engine.phase == .focus, focus.engine.isActive { Circle().strokeBorder(tint, lineWidth: 1.5) } }
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(done) of \(total) sessions done before the long break")
        .help("\(done) of \(total) sessions done before the long break")
    }
}

/// What the session is about: a title, with recent ones to pick from, and a category.
struct TaskField: View {
    @Bindable var focus: FocusController
    let history: HistoryStore

    var body: some View {
        let category = history.category(focus.categoryID)
        HStack(spacing: 6) {
            Menu {
                Button("No Category") { focus.pick(nil) }
                Divider()
                ForEach(history.categories) { category in
                    Button { focus.pick(category.id) } label: { Label { Text(category.name) } icon: { category.color.dot } }
                }
            } label: {
                Circle().fill(category?.color.color ?? .secondary.opacity(0.5)).frame(width: 11, height: 11).padding(5).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help(category.map { "Category: \($0.name)" } ?? "Choose a category")
            .accessibilityLabel("Category: \(category?.name ?? "none")")

            TextField("What are you working on?", text: $focus.title).textFieldStyle(.plain).lineLimit(1)

            Menu {
                Section("Recent") {
                    ForEach(history.recentTitles(), id: \.self) { title in Button(title) { focus.title = title } }
                }
            } label: {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(5).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Recent titles").accessibilityLabel("Recent titles")
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(.primary.opacity(0.1), in: .rect(cornerRadius: 12))
    }
}

/// Stop, the main button, and skip.
struct TimerButtons: View {
    let focus: FocusController
    @Environment(\.appModel) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let engine = focus.engine, colors = engine.buttonTint(model.history.category(focus.categoryID)).asButton(scheme)
        HStack(spacing: 14) {
            // Where the main button stops a break, this one pauses it.
            if focus.endsOnToggle { side("pause.fill", "Pause") { focus.pause() } } else {
                side("stop.fill", "Stop and save") { focus.stop() }
                    .disabled(!engine.isActive || !focus.canInterrupt)
            }
            Button(action: once { focus.toggle() }) {
                Text(mainTitle).font(.body.weight(.semibold)).foregroundStyle(colors.label).frame(maxWidth: .infinity).frame(height: 24)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).tint(colors.fill)
            .disabled(engine.status == .running && !focus.canInterrupt)
            side("forward.end.fill", engine.phase == .focus ? "Finish and take a break" : "Skip the break") { focus.skip() }
                .disabled(!focus.canSkip || engine.status == .overtime)      // past the end, the main button does this
        }
    }

    private var mainTitle: String {
        switch focus.engine.status {
        case .idle: focus.engine.phase == .focus ? "Start Focus" : "Start Break"
        case .running: focus.endsOnToggle ? "End Break" : focus.canInterrupt ? "Pause" : "Committed"
        case .paused: "Resume"
        case .overtime: focus.engine.phase == .focus ? "Start Break" : "Start Focus"
        }
    }

    private func side(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: once(action)) { Image(systemName: symbol).font(.body).frame(width: 34, height: 34).background(.primary.opacity(0.12), in: .circle).contentShape(.circle) }
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

/// Asks how the last session went. One tap and an optional note.
struct ReflectionCard: View {
    @Bindable var focus: FocusController
    let session: Session

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("How did that go?").font(.subheadline.weight(.medium))
                Spacer()
                ForEach(Rating.allCases, id: \.self) { rating in
                    let isChosen = session.rating == rating
                    Button { focus.rate(isChosen ? nil : rating) } label: {
                        Image(systemName: isChosen ? rating.symbol + ".fill" : rating.symbol)
                            .foregroundStyle(isChosen ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            .frame(width: 26, height: 22).contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(rating.name).accessibilityLabel(rating.name)
                }
            }
            TextField("Add a note", text: Binding { focus.noteDraft ?? session.note } set: { focus.noteDraft = $0 })
                .textFieldStyle(.plain)
                .onSubmit { focus.dismissReflection() }
                .onDisappear { focus.saveNote() }
        }
        .padding(12)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 14))
    }
}

/// Today against the daily goal.
struct TodaySummary: View {
    @Environment(\.appModel) private var model

    var body: some View {
        _ = (model.history.revision, model.windows.navigation.today)
        let today = Calendar.current.startOfDay(for: .now)
        let sessions = model.history.sessions(from: today)
        let seconds = sessions.reduce(0) { $0 + $1.active }
        let goal = TimeInterval(model.settings.prefs.dailyGoalMinutes * 60)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("\(Text(DurationFormat.short(seconds)).fontWeight(.semibold)) \(Text(goal > 0 ? "of \(DurationFormat.short(goal)) today" : "today").foregroundStyle(.secondary))")
                Spacer()
                Text(sessions.count == 1 ? "1 session" : "\(sessions.count) sessions").foregroundStyle(.secondary)
            }
            .font(.subheadline).monospacedDigit()
            if goal > 0 { ShareBar(value: seconds / goal, color: seconds >= goal ? .green : .orange) }
        }
        .accessibilityElement(children: .combine)
    }
}
