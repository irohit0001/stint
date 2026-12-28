import SwiftUI

/// What drops down from the menu bar.
struct PanelView: View {
    @Environment(\.appModel) private var model
    @FocusState private var isAtStart: Bool?
    let close: () -> Void

    var body: some View {
        let focus = model.focus, engine = focus.engine
        let tint = engine.phase.tint(model.history.category(focus.categoryID))
        VStack(spacing: 14) {
            HStack {
                PhaseMenu()
                Spacer()
                CycleDots(focus: focus, total: model.settings.prefs.preset.sessionsPerCycle, tint: tint)
            }
            Dial(focus: focus, tint: tint)
            if engine.phase == .focus { TaskField(focus: focus, history: model.history) }
            TimerButtons(focus: focus)
            if model.settings.prefs.asksForReflection, let last = focus.lastFocus, engine.phase.isBreak || engine.status == .idle { ReflectionCard(focus: focus, session: last).id(last.id) }
            Divider()
            TodaySummary()
            HStack(spacing: 4) {
                corner("macwindow", "Open Stint") { model.windows.showMain(.timer) }
                corner("chart.bar", "Statistics") { model.windows.showMain(.statistics) }
                corner("gearshape", "Settings") { model.windows.showSettings() }
                Spacer()
                Menu {
                    Button("Add 5 Minutes") { focus.extend(minutes: 5) }.disabled(!engine.isActive)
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

    var body: some View {
        let focus = model.focus, engine = focus.engine
        Menu {
            Section("Next up") {
                ForEach(Phase.allCases, id: \.self) { phase in
                    Toggle(isOn: Binding { engine.phase == phase } set: { _ in focus.prepare(phase) }) { Label(phase.name, systemImage: phase.symbol) }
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
            Label(engine.phase.name, systemImage: engine.phase.symbol).font(.headline)
        }
        .menuStyle(.button).buttonStyle(.plain).fixedSize()
    }
}
