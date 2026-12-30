import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, timer, alerts, blocking, calendar, automation, slack, keyboard, data

    var id: Self { self }
    var name: String {
        switch self {
        case .alerts: "Alerts & Sound"
        case .data: "Data & Sync"
        default: rawValue.capitalized
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .timer: "timer"
        case .alerts: "bell"
        case .blocking: "hand.raised"
        case .calendar: "calendar"
        case .automation: "bolt"
        case .slack: "bubble.left.and.bubble.right"
        case .keyboard: "keyboard"
        case .data: "externaldrive"
        }
    }
}

struct SettingsView: View {
    @Environment(\.appModel) private var model

    var body: some View {
        @Bindable var navigation = model.windows.navigation
        NavigationSplitView {
            List(SettingsTab.allCases, selection: Binding($navigation.settingsTab)) { tab in SidebarLabel(name: tab.name, symbol: tab.symbol).tag(tab) }
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                switch navigation.settingsTab {
                case .general: GeneralSettings()
                case .timer: TimerSettings()
                case .alerts: AlertSettings()
                case .blocking: BlockingSettings()
                case .calendar: CalendarSettings()
                case .automation: AutomationSettings()
                case .slack: SlackSettings()
                case .keyboard: KeyboardSettings()
                case .data: DataSettings()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(navigation.settingsTab.name)
        }
    }
}

struct GeneralSettings: View {
    @Environment(\.appModel) private var model
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                Toggle("Open Stint when you log in", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, wanted in setLogin(wanted) }
                if let loginProblem { Text(loginProblem).foregroundStyle(.secondary) }
                Toggle("Always show Stint in the Dock", isOn: $settings.prefs.keepsDockIcon)
                    .onChange(of: settings.prefs.keepsDockIcon) { _, keeps in if keeps { NSApp.setActivationPolicy(.regular) } }
            }
            Section {
                Picker("Show in the menu bar", selection: $settings.prefs.menuBarStyle) {
                    Text("Ring only").tag(Preferences.MenuBarStyle.icon)
                    Text("Minutes left").tag(Preferences.MenuBarStyle.minutes)
                    Text("Minutes and seconds").tag(Preferences.MenuBarStyle.seconds)
                }
            } footer: { Text("Counting seconds redraws the menu bar 60 times as often, which uses a little more battery.") }
        }
    }

    private func setLogin(_ wanted: Bool) {
        loginProblem = nil
        guard wanted != (SMAppService.mainApp.status == .enabled) else { return }
        do { try wanted ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {
            loginProblem = "macOS refused: \(error.localizedDescription) You can also add Stint in System Settings, under General, Login Items."
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

struct TimerSettings: View {
    @Environment(\.appModel) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section("Durations") {
                Picker("Use", selection: $settings.prefs.presetID) { ForEach(settings.prefs.presets) { Text($0.name).tag($0.id) } }
                if let index = settings.prefs.presets.firstIndex(where: { $0.id == settings.prefs.preset.id }) {
                    TextField("Name", text: $settings.prefs.presets[index].name)
                    minutes("Focus", $settings.prefs.presets[index].focusMinutes, 1...180)
                    minutes("Short break", $settings.prefs.presets[index].shortBreakMinutes, 1...60)
                    minutes("Long break", $settings.prefs.presets[index].longBreakMinutes, 1...180)
                    LabeledContent("Long break after") {
                        HStack(spacing: 6) {
                            Text(settings.prefs.presets[index].sessionsPerCycle == 1 ? "every session" : "\(settings.prefs.presets[index].sessionsPerCycle) sessions")
                            Stepper("Long break after", value: $settings.prefs.presets[index].sessionsPerCycle, in: 1...12).labelsHidden()
                        }
                    }
                }
                HStack {
                    Button("Add Durations") {
                        var copy = settings.prefs.preset
                        copy.id = UUID()
                        copy.name = "My Durations"
                        settings.prefs.presets.append(copy)
                        settings.prefs.presetID = copy.id
                    }
                    Spacer()
                    Button("Remove “\(settings.prefs.preset.name)”", role: .destructive) {
                        let gone = settings.prefs.preset.id
                        settings.prefs.presets.removeAll { $0.id == gone }
                        settings.prefs.presetID = settings.prefs.presets[0].id
                    }
                    .disabled(settings.prefs.presets.count < 2)
                }
            }
            Section("When time is up") {
                Toggle(isOn: $settings.prefs.countsOvertime) {
                    Text("Log the time until I stop")
                    Text("Otherwise each session and break is logged at its planned length.")
                }
                Picker("Remind me while I run over", selection: $settings.prefs.overtimeReminder) {
                    Text("Never").tag(0)
                    ForEach([2, 5, 10, 15], id: \.self) { Text("Every \($0) minutes").tag($0) }
                }
                Toggle("Start breaks without asking", isOn: $settings.prefs.startsBreaks)
                Toggle(isOn: $settings.prefs.countsBreaksUp) {
                    Text("Time breaks with the stopwatch")
                    Text("Breaks have no set length. Stint logs them until you're back, and doesn't ring.")
                }
                Toggle(isOn: $settings.prefs.startsFocus) {
                    Text("Start the next focus session without asking")
                    Text("Only if you're at your Mac. Otherwise it waits for you.")
                }
            }
            Section("When you're away") {
                Toggle(isOn: $settings.prefs.pausesOnSleep) {
                    Text("Pause focus when the Mac sleeps or locks")
                    Text("When you're back, you choose whether the time away counts. Once time is up, it doesn't. Breaks keep counting.")
                }
                Picker("Pause focus if I stop typing and moving the mouse", selection: $settings.prefs.awayMinutes) {
                    Text("Never").tag(0)
                    ForEach([3, 5, 10, 15, 30], id: \.self) { Text("After \($0) minutes").tag($0) }
                }
            }
            Section {
                Toggle(isOn: $settings.prefs.commitment) {
                    Text("Commitment mode")
                    Text("Once a focus session starts, you can't pause, skip, stop or quit until time is up.")
                }
                .disabled(!model.focus.canInterrupt)
            }
        }
    }

    private func minutes(_ name: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        LabeledContent(name) {
            HStack(spacing: 6) {
                TextField(name, value: Binding { value.wrappedValue } set: { value.wrappedValue = min(range.upperBound, max(range.lowerBound, $0)) }, format: .number).labelsHidden().multilineTextAlignment(.trailing).frame(width: 52)
                Text("min").foregroundStyle(.secondary)
                Stepper(name, value: value, in: range).labelsHidden()
            }
        }
    }
}

struct AlertSettings: View {
    @Environment(\.appModel) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section("When time is up") {
                sound("When focus ends", $settings.prefs.focusRing)
                sound("When a break ends", $settings.prefs.breakRing)
                Slider(value: $settings.prefs.soundVolume, in: 0...1) { Text("Volume") } onEditingChanged: { if !$0 { model.alerts.play(settings.prefs.focusRing) } }
                Toggle(isOn: $settings.prefs.ringsUntilAnswered) {
                    Text("Ring until I answer")
                    Text("For up to a minute. Otherwise the sound plays once.")
                }
            }
            Section("Around your sessions") {
                Toggle("Tell me 2 minutes before focus ends", isOn: $settings.prefs.warnsBeforeEnd)
                Toggle(isOn: $settings.prefs.fullScreenBreak) {
                    Text("Fill the screen during breaks")
                    Text("Helps you step away. You can hide it or skip the break. Not for breaks timed with the stopwatch.")
                }
                Toggle("Ask how each session went", isOn: $settings.prefs.asksForReflection)
            }
            Section("During focus") {
                Picker("Background sound", selection: $settings.prefs.ambience) {
                    Text("None").tag(Preferences.Ambience.none)
                    Divider()
                    Text("Ticking clock").tag(Preferences.Ambience.ticking)
                    Text("Brown noise").tag(Preferences.Ambience.brown)
                    Text("Rain").tag(Preferences.Ambience.rain)
                    Text("Waves").tag(Preferences.Ambience.waves)
                }
                .onChange(of: settings.prefs.ambience) { model.ambience.preview() }
                Slider(value: $settings.prefs.ambienceVolume, in: 0...1) { Text("Volume") } onEditingChanged: { if !$0 { model.ambience.preview() } }.disabled(settings.prefs.ambience == .none)
            }
        }
    }

    private func sound(_ name: String, _ value: Binding<String>) -> some View {
        Picker(name, selection: value) {
            Text("None").tag("")
            Section("Ringtones") { ForEach(Ringer.ringtones, id: \.self) { Text($0).tag($0) } }
            Section("Short sounds") { ForEach(Ringer.shortSounds, id: \.self) { Text($0).tag($0) } }
        }
        .onChange(of: value.wrappedValue) { _, new in model.alerts.play(new) }
    }
}
