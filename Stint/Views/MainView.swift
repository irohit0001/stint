import SwiftUI

struct MainView: View {
    @Environment(\.appModel) private var model

    var body: some View {
        @Bindable var navigation = model.windows.navigation
        NavigationSplitView {
            List(Page.allCases, selection: Binding($navigation.page)) { page in SidebarLabel(name: page.name, symbol: page.symbol).tag(page) }
                .safeAreaInset(edge: .bottom) { SidebarFooter() }
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 240)      // only counts when it comes last
        } detail: {
            switch navigation.page {
            case .timer: TimerPage()
            case .day: DayPage()
            case .history: HistoryPage()
            case .statistics: StatisticsPage()
            case .goals: GoalsPage()
            }
        }
        .environment(\.isInSight, navigation.isInSight)
    }
}

/// One weight for all rows: left alone, the system keeps the first selected row bold after the selection has moved on.
struct SidebarLabel: View {
    let name: String
    let symbol: String

    var body: some View { Label { Text(name).fontWeight(.regular) } icon: { Image(systemName: symbol) } }
}

/// Keeps the running timer in sight on the other pages.
private struct SidebarFooter: View {
    @Environment(\.appModel) private var model

    var body: some View {
        let focus = model.focus
        VStack(alignment: .leading, spacing: 10) {
            if focus.engine.isActive, model.windows.navigation.page != .timer {
                Button { model.windows.navigation.page = .timer } label: {
                    HStack {
                        Image(systemName: focus.engine.phase.symbol).foregroundStyle(focus.engine.phase.tint(model.history.category(focus.categoryID)))
                        Ticking(engine: focus.engine) { Text(focus.engine.clock(at: $0)).monospacedDigit() }
                        Spacer()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Button { model.windows.showSettings() } label: { Label("Settings", systemImage: "gearshape").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

struct TimerPage: View {
    @Environment(\.appModel) private var model

    var body: some View {
        let focus = model.focus, engine = focus.engine
        let tint = engine.phase.tint(model.history.category(focus.categoryID))
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 22) {
                    HStack(spacing: 14) {
                        PhaseMenu()
                        CycleDots(focus: focus, total: model.settings.prefs.preset.sessionsPerCycle, tint: tint)
                    }
                    if engine.status == .idle { ModePicker(focus: focus).frame(width: 220) }
                    Dial(focus: focus, tint: tint, size: min(320, max(220, area.size.height - 360)))
                    VStack(spacing: 16) {
                        if engine.phase == .focus { TaskField(focus: focus, history: model.history) }
                        TimerButtons(focus: focus)
                        if model.settings.prefs.asksForReflection, let last = focus.lastFocus, engine.phase.isBreak || engine.status == .idle { ReflectionCard(focus: focus, session: last).id(last.id) }
                        DaySummary(day: model.windows.navigation.today).padding(.top, 6)
                    }
                    .frame(width: 330)
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .navigationTitle("Timer")
        .toolbar {
            ToolbarItemGroup {
                Button("Add 5 Minutes", systemImage: "goforward.5") { focus.extend(minutes: 5) }.disabled(!focus.canExtend)
                Menu("More", systemImage: "ellipsis") {
                    Button("Take a Break Now") { focus.start(.shortBreak) }.disabled(!focus.canInterrupt)
                    Button("Take a Break with the Stopwatch") { focus.start(.shortBreak, stopwatch: true) }.disabled(!focus.canInterrupt)
                    Button("Switch to Stopwatch") { focus.useStopwatch(true) }.disabled(!focus.canExtend || !focus.canInterrupt)
                    Divider()
                    Button("Discard Without Saving") { focus.discard() }.disabled(!engine.isActive || !focus.canInterrupt)
                }
            }
        }
    }
}

/// The full-screen break.
struct BreakView: View {
    @Environment(\.appModel) private var model
    let showsControls: Bool
    let hide: () -> Void

    var body: some View {
        let focus = model.focus
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            if showsControls {
                VStack(spacing: 28) {
                    Text(focus.engine.phase == .longBreak ? "Take a long break" : "Take a break").font(.largeTitle.weight(.semibold))
                    Ticking(engine: focus.engine) { Text(focus.engine.clock(at: $0)).font(.system(size: 120, weight: .thin)).monospacedDigit() }
                    Text("Stand up, look out of a window, get some water.").font(.title3).foregroundStyle(.secondary)
                    if model.settings.prefs.asksForReflection, let last = focus.lastFocus { ReflectionCard(focus: focus, session: last).id(last.id).frame(width: 340) }
                    HStack(spacing: 14) {
                        Button("Hide This Screen", action: hide)
                        Button("Skip Break", action: once { focus.skip() })
                    }
                    .buttonStyle(.glass).controlSize(.large)
                }
                .padding(40)
            }
        }
    }
}
