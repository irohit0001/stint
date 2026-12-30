import SwiftUI

/// Dots for the sessions in this cycle: filled when done, ringed for the one now.
struct CycleDots: View {
    let focus: FocusController
    let total: Int
    let tint: Color
    var size: CGFloat = 8

    var body: some View {
        let done = min(focus.engine.finishedInCycle, total)
        HStack(spacing: size * 0.75) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < done ? AnyShapeStyle(tint) : AnyShapeStyle(.primary.opacity(0.25)))
                    .overlay { if index == done, focus.engine.phase == .focus, focus.engine.isActive { Circle().strokeBorder(tint, lineWidth: size > 6 ? 1.5 : 1) } }
                    .frame(width: size, height: size)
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

/// Stop, the main button, and skip. Before anything runs, the first one starts without a time limit.
struct TimerButtons: View {
    let focus: FocusController
    /// Where there is room for words.
    var isRoomy = false
    @Environment(\.appModel) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let engine = focus.engine, colors = engine.buttonTint(model.history.category(focus.categoryID)).asButton(scheme)
        HStack(spacing: 12) {
            if engine.status == .idle { noLimit }
            // Where the main button ends a break, this one pauses it.
            else if focus.endsOnToggle { side("pause.fill", "Pause") { focus.pause() } }
            else { side("stop.fill", "Stop and save") { focus.stop() }.disabled(!focus.canInterrupt) }
            Button(action: once { focus.toggle() }) {
                Text(mainTitle).font(.body.weight(.semibold)).foregroundStyle(colors.label).frame(maxWidth: .infinity).frame(height: 24)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).tint(colors.fill)
            .disabled(engine.status == .running && !focus.canInterrupt)
            .checked("main")
            // Only where there is something to move on from. Past the end, the main button does this.
            if engine.status != .overtime, engine.isActive || focus.canSkip {
                side("forward.end.fill", engine.phase == .focus ? "Finish and take a break" : "Skip the break") { focus.skip() }.disabled(!focus.canSkip).checked("skip")
            }
        }
    }

    /// For when nobody knows how long it will take.
    private var noLimit: some View {
        Menu {
            Section("No time limit") {
                Button { focus.start(.focus, openEnded: true) } label: { Label("Focus", systemImage: Phase.focus.symbol) }
                Button { focus.start(.shortBreak, openEnded: true) } label: { Label("Break", systemImage: Phase.shortBreak.symbol) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "infinity").font(.body.weight(.medium))
                if isRoomy { Text("No limit").font(.subheadline.weight(.medium)) }
            }
            .frame(minWidth: 34).frame(height: 34).padding(.horizontal, isRoomy ? 12 : 0)
            .background(.primary.opacity(0.12), in: .capsule).contentShape(.capsule)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Start with no time limit. It counts until you stop it.").accessibilityLabel("Start with no time limit")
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
