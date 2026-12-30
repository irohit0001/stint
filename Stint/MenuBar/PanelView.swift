import SwiftUI

/// What drops down from the menu bar: a small card while the timer runs, or everything.
struct PanelView: View {
    @Environment(\.appModel) private var model
    @FocusState private var isAtStart: Bool?
    @State var showsAll: Bool
    let close: () -> Void

    var body: some View {
        let focus = model.focus, engine = focus.engine
        let tint = engine.phase.tint(model.history.category(focus.categoryID))
        Group {
            if showsAll || !engine.isCounting { everything(focus, engine, tint) } else {
                TimerCard(focus: focus, tint: tint, showAll: { showsAll = true }, close: close)
                    .background(alignment: .topLeading) { start }
                    .defaultFocus($isAtStart, true)
                    .onGlass(radius: 28, isDark: true)
            }
        }
        // Once there is something to answer, it stays whole.
        .onChange(of: engine.isCounting) { _, counts in if !counts { showsAll = true } }
    }

    private func everything(_ focus: FocusController, _ engine: TimerEngine, _ tint: Color) -> some View {
        VStack(spacing: 14) {
            HStack {
                PhaseMenu(namesDurations: model.settings.prefs.preset.sessionsPerCycle <= 4)      // more dots leave no room
                Spacer()
                CycleDots(focus: focus, total: model.settings.prefs.preset.sessionsPerCycle, tint: tint)
            }
            if engine.status == .idle { ModePicker(focus: focus) }
            Dial(focus: focus, tint: tint)
            if engine.phase == .focus { TaskField(focus: focus, history: model.history) }
            TimerButtons(focus: focus)
            if model.settings.prefs.asksForReflection, let last = focus.lastFocus, engine.phase.isBreak || engine.status == .idle { ReflectionCard(focus: focus, session: last).id(last.id) }
            Divider()
            DaySummary(day: model.windows.navigation.today)
            HStack(spacing: 4) {
                corner("macwindow", "Open Stint") { model.windows.showMain(.timer) }
                corner("chart.bar", "Statistics") { model.windows.showMain(.statistics) }
                corner("gearshape", "Settings") { model.windows.showSettings() }
                Spacer()
                Menu {
                    Button("Add 5 Minutes") { focus.extend(minutes: 5) }.disabled(!focus.canExtend)
                    Button("Switch to Stopwatch") { focus.useStopwatch(true) }.disabled(!focus.canExtend || !focus.canInterrupt)
                    Button("Discard Without Saving") { focus.discard() }.disabled(!engine.isActive || !focus.canInterrupt)
                    Divider()
                    Button("Quit Stint") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis").frame(width: 28, height: 24).contentShape(.rect) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More").accessibilityLabel("More")
            }
            .foregroundStyle(.secondary)
        }
        .background(alignment: .topLeading) { start }
        .defaultFocus($isAtStart, true)
        .padding(18)
        .frame(width: 304)
        .onGlass(radius: 26)
    }

    /// Where the keyboard starts: on nothing. With keyboard navigation turned on, macOS would otherwise outline
    /// the first control each time the panel opens. Tab goes on to that one.
    private var start: some View {
        Color.clear.frame(width: 1, height: 1).focusable().focusEffectDisabled().focused($isAtStart, equals: true).accessibilityHidden(true)
    }

    private func corner(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button { close(); action() } label: { Image(systemName: symbol).frame(width: 28, height: 24).contentShape(.rect) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

/// Names the phase, and while idle lets the user pick another one or other durations.
struct PhaseMenu: View {
    @Environment(\.appModel) private var model
    var namesDurations = true

    private var durations: String {
        let name = model.settings.prefs.preset.name
        return name.count > 14 ? name.prefix(13).trimmingCharacters(in: .whitespaces) + "…" : name
    }

    var body: some View {
        let focus = model.focus, engine = focus.engine
        Menu {
            Section("Next up") {
                ForEach(engine.isStopwatch ? [.focus, .shortBreak] : Phase.allCases, id: \.self) { phase in
                    Toggle(isOn: Binding { engine.phase == phase || engine.isStopwatch && engine.phase.isBreak && phase.isBreak } set: { _ in focus.prepare(phase) }) { Label(phase.name(isStopwatch: engine.isStopwatch), systemImage: phase.symbol) }
                        .disabled(engine.isActive)
                }
            }
            Section("Durations") {
                ForEach(model.settings.prefs.presets) { preset in
                    Toggle(isOn: Binding { model.settings.prefs.preset.id == preset.id } set: { _ in model.settings.prefs.presetID = preset.id }) {
                        Text(preset.name)
                        Text(preset.summary)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Label(engine.phaseName, systemImage: engine.phase.symbol).font(.headline)
                // Which durations are in use. The stopwatch has none.
                if namesDurations, !engine.isStopwatch { Text(durations).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .menuStyle(.button).buttonStyle(.plain).fixedSize()
    }
}

/// Counts down to an end, or up until the user stops it.
struct ModePicker: View {
    let focus: FocusController

    var body: some View {
        Picker("Count with", selection: Binding { focus.engine.isStopwatch } set: { focus.useStopwatch($0) }) {
            Text("Timer").tag(false)
            Text("Stopwatch").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden()
        .help("The stopwatch counts up until you stop it. It never rings.")
    }
}
