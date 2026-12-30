import AppKit
import Observation
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case timer, day, history, statistics, goals

    var id: Self { self }
    var name: String { self == .goals ? "Goal & Categories" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .timer: "timer"
        case .day: "calendar.day.timeline.left"
        case .history: "list.bullet"
        case .statistics: "chart.bar"
        case .goals: "target"
        }
    }
}

@Observable final class Navigation {
    var page = Page.timer
    var settingsTab = SettingsTab.general
    /// Whether any part of the main window can be seen. Its clocks stand still when not.
    var isInSight = true
    /// Changes at midnight, so an open window moves on to the new day.
    private(set) var today = Calendar.current.startOfDay(for: .now)
    /// Kept here so moving between pages does not lose the place.
    var day = Calendar.current.startOfDay(for: .now)
    var span = Statistics.Span.week
    /// Whether the log of today is open on the Timer page.
    var showsLog = false

    func dayChanged(to date: Date = .now) {
        let before = today
        today = Calendar.current.startOfDay(for: date)
        if day == before { day = today }
    }
}

/// Makes windows when they are asked for and lets go of them when they close, so between uses the
/// app is only its menu bar item.
final class WindowCoordinator: NSObject, NSWindowDelegate {
    let navigation = Navigation()
    private var main: NSWindow?
    private var settings: NSWindow?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.navigation.dayChanged() }
        }
    }

    func showMain(_ page: Page?) {
        if let page { navigation.page = page }
        if main == nil {
            let window = makeWindow(MainView().environment(\.appModel, .shared), size: NSSize(width: 960, height: 640), minimum: NSSize(width: 760, height: 520))
            window.setFrameAutosaveName(Paths.isTestRun ? "" : "Main")
            main = window
            navigation.isInSight = true
            navigation.showsLog = false
            navigation.dayChanged()
            navigation.day = navigation.today
        }
        present(main)
        AppModel.shared.sync.pull()
    }

    /// Opens the Timer page with the log of today, once there is a window for it to hang from.
    func showLog() {
        showMain(.timer)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            navigation.showsLog = true
        }
    }

    func showSettings(_ tab: SettingsTab? = nil) {
        if let tab { navigation.settingsTab = tab }
        if settings == nil {
            let window = makeWindow(SettingsView().environment(\.appModel, .shared), size: NSSize(width: 720, height: 560), minimum: NSSize(width: 660, height: 440))
            window.collectionBehavior = .fullScreenNone
            settings = window
        }
        present(settings)
    }

    private func makeWindow(_ view: some View, size: NSSize, minimum: NSSize) -> NSWindow {
        let host = NSHostingController(rootView: view.looksActiveInTests())
        host.sceneBridgingOptions = .all
        host.sizingOptions = []
        // In this order, or the window replaces the title SwiftUI has just set with "Untitled".
        let frame = NSRect(origin: .zero, size: size), style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        #if DEBUG
        let window = Paths.isTestRun && Checks.wantsFrontWindow ? FrontWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: true) : NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: true)
        #else
        let window = NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: true)
        #endif
        window.contentViewController = host
        window.toolbarStyle = .unified
        window.setContentSize(size)
        window.contentMinSize = minimum
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    private func present(_ window: NSWindow?) {
        if Paths.isTestRun, let window { return window.orderBeneathDesktop() }
        // A Dock icon and menus while a window is open, like any other app.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    #if DEBUG
    var windowsForSnapshots: (main: NSWindow?, settings: NSWindow?) { (main, settings) }
    #endif

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let main, notification.object as? NSWindow === main else { return }
        navigation.isInSight = main.occlusionState.contains(.visible)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === main { main = nil }
        if window === settings { settings = nil }
        Task {
            window.contentViewController = nil
            guard main == nil, settings == nil else { return }
            if !AppModel.shared.settings.prefs.keepsDockIcon { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

extension EnvironmentValues {
    @Entry var appModel: AppModel = .shared
}

extension View {
    /// Controls lose their colour in a window that isn't in front. Test windows never are, so this keeps them as people will see them.
    func looksActiveInTests() -> some View { transformEnvironment(\.appearsActive) { if Paths.isTestRun { $0 = true } } }
}

extension NSWindow {
    /// Test runs only: on the display, so it can be photographed and measured, but beneath the desktop
    /// picture and never taking the keyboard, so whoever is using the Mac can carry on.
    func orderBeneathDesktop() {
        ignoresMouseEvents = true
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "visible") { return orderFrontRegardless() }
        #endif
        level = Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        orderFrontRegardless()
    }
}
