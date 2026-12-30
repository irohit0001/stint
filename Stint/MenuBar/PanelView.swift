import SwiftUI

/// What drops down from the menu bar: a small card while the timer runs, or everything.
struct PanelView: View {
    @Environment(\.appModel) private var model
    @State var showsAll: Bool
    let close: () -> Void

    var body: some View {
        let focus = model.focus, engine = focus.engine
        let tint = engine.phase.tint(model.history.category(focus.categoryID))
        Group {
            if showsAll || !engine.isCounting { everything(focus, engine, tint) } else {
                TimerCard(focus: focus, tint: tint, showAll: { showsAll = true }, close: close)
                    .startsWithoutFocus()
                    .onGlass(radius: 28, isDark: true)
            }
        }
        // Once there is something to answer, it stays whole.
        .onChange(of: engine.isCounting) { _, counts in if !counts { showsAll = true } }
    }

    private func everything(_ focus: FocusController, _ engine: TimerEngine, _ tint: Color) -> some View {
        let sessions = model.settings.prefs.preset.sessionsPerCycle
        return VStack(spacing: 14) {
            HStack {
                PhaseMenu()
                Spacer()
                more(focus, engine)
            }
            Dial(focus: focus, tint: tint, size: 172)
                // Under the time, where more than these don't fit.
                .overlay { if sessions <= 8 { CycleDots(focus: focus, total: sessions, tint: tint, size: 5).offset(y: 44).allowsHitTesting(false) } }
                .checked("dial")
            if engine.phase == .focus { TaskField(focus: focus, history: model.history) }
            TimerButtons(focus: focus)
            if model.settings.prefs.asksForReflection, let last = focus.lastFocus, engine.phase.isBreak || engine.status == .idle { ReflectionCard(focus: focus, session: last).id(last.id) }
            DayLine(day: model.windows.navigation.today) { close(); model.windows.showLog() }
        }
        .startsWithoutFocus(again: engine.phase)
        .padding(16)
        .frame(width: Self.width)
        .onGlass(radius: 26)
    }

    static let width = 272.0

    private func more(_ focus: FocusController, _ engine: TimerEngine) -> some View {
        Menu {
            Button("Open Stint") { close(); model.windows.showMain(.timer) }
            Button("Statistics") { close(); model.windows.showMain(.statistics) }
            Button("Settings…") { close(); model.windows.showSettings() }
            Divider()
            if engine.isActive {
                Button("Add 5 Minutes") { focus.extend(minutes: 5) }.disabled(!focus.canExtend)
                Button("Remove Time Limit") { focus.removeLimit() }.disabled(!focus.canExtend || !focus.canInterrupt)
                Button("Break with No Time Limit") { focus.start(.shortBreak, openEnded: true) }.disabled(!focus.canInterrupt)
                Button("Discard Without Saving") { focus.discard() }.disabled(!focus.canInterrupt)
                Divider()
            }
            Button("Quit Stint") { NSApp.terminate(nil) }
        } label: { Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 26, height: 22).contentShape(.rect) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More").accessibilityLabel("More")
    }
}

/// Names the phase, and while idle lets the user pick another one or other durations.
struct PhaseMenu: View {
    @Environment(\.appModel) private var model
    @FocusState private var hasKeyboard: Bool
    @State private var isHovering = false

    private var durations: String {
        let name = model.settings.prefs.preset.name
        return name.count > 14 ? name.prefix(13).trimmingCharacters(in: .whitespaces) + "…" : name
    }

    var body: some View {
        let focus = model.focus, engine = focus.engine, breaksAreOpen = model.settings.prefs.countsBreaksUp
        Menu {
            Section("Next up") {
                ForEach(breaksAreOpen ? [.focus, .shortBreak] : Phase.allCases, id: \.self) { phase in
                    Toggle(isOn: Binding { engine.phase == phase || breaksAreOpen && engine.phase.isBreak && phase.isBreak } set: { _ in focus.prepare(phase) }) { Label(phase.name(isOpenEnded: breaksAreOpen), systemImage: phase.symbol) }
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
                Text(engine.isOpenEnded ? "No time limit" : durations).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.primary.opacity(isHovering || hasKeyboard ? 0.08 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).fixedSize()
        // The system's frame sits right on the letters. This shows the same more softly.
        .focused($hasKeyboard).focusEffectDisabled()
        #if DEBUG
        .onChange(of: hasKeyboard, initial: true) { Checks.titleHasKeyboard = $1 }
        #endif
        .onHover { isHovering = $0 }
        .padding(.horizontal, -8).padding(.vertical, -4)
    }
}
