import AppKit
import SwiftUI

/// The menu bar item: a plain icon, and while the timer runs a capsule with a ring that empties and, if wanted, the time.
final class StatusItemController: NSObject, NSStatusItemExpandedInterfaceDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let focus: FocusController
    private let settings: SettingsStore
    private let panel: TimerPanel
    private var ticker: (any DispatchSourceTimer)?
    private var tickLength: TimeInterval = 0
    private let color: () -> Color
    private struct Face: Equatable {
        var glyph: TimerCapsule.Glyph
        var text = ""
        /// None while idle, when the icon looks like all the others.
        var color: Color?
        var isDimmed = false
        var ground = TimerCapsule.Ground.capsule
    }
    private var shown: Face?
    /// macOS highlights the item while its panel is open.
    private var isHighlighted = false { didSet { draw() } }
    private var screenIsOff = false
    private var rightClicks: Any?

    /// Where the popup hangs from.
    var button: NSStatusBarButton? { item.button }

    init(focus: FocusController, settings: SettingsStore, color: @escaping () -> Color, onPanel: @escaping (Bool) -> Void) {
        self.focus = focus
        self.settings = settings
        self.color = color
        panel = TimerPanel()
        super.init()
        item.autosaveName = "Stint"
        #if DEBUG
        // A second timer in the menu bar would only confuse whoever is using the Mac during a test.
        if Paths.isTestRun { item.isVisible = UserDefaults.standard.bool(forKey: "visible") }
        #endif
        item.expandedInterfaceDelegate = self
        item.button?.imagePosition = .imageOnly
        panel.onClose = { [weak self] in self?.item.expandedInterfaceSession?.cancel() }
        panel.onChange = onPanel

        focus.observe { [weak self] _ in self?.refresh() }
        settings.onChange { [weak self] old, new in if old.menuBarStyle != new.menuBarStyle { self?.refresh() } }
        // Nobody can see the menu bar while the display is off, so nothing needs to be drawn.
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(screenWentOff), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(screenCameOn), name: NSWorkspace.screensDidWakeNotification, object: nil)
        rightClicks = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
            guard let self, let button = item.button, event.window === button.window else { return event }
            showMenu(from: button)
            return nil
        }
        refresh()
    }

    // MARK: The panel

    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        isHighlighted = true
        panel.show(under: statusItem.button)
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        isHighlighted = false
        panel.hide()
    }

    func togglePanel(whole: Bool = false) {
        if panel.isShown { panel.close() } else { panel.show(under: item.button, whole: whole) }
    }

    #if DEBUG
    var panelForSnapshot: NSWindow? { panel.windowForSnapshot }

    /// What macOS says when someone clicks on the item, and when the panel is closed again.
    func pretend(isOpen: Bool) {
        if isOpen { statusItem(item, didBegin: NSStatusItemExpandedInterfaceSession()) } else { statusItemDidEndExpandedInterfaceSession(item, animated: false) }
    }
    #endif

    private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.items = MainMenu.timerItems() + [
            .separator(),
            MainMenu.item("Open Stint", #selector(AppDelegate.showTimer)),
            MainMenu.item("Statistics", #selector(AppDelegate.showStatistics)),
            MainMenu.item("Settings…", #selector(AppDelegate.showSettings), ","),
            .separator(),
            MainMenu.item("Quit Stint", #selector(NSApplication.terminate(_:)), "q"),
        ]
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 5), in: button)
    }

    // MARK: Drawing

    @objc private func screenWentOff() { screenIsOff = true; refresh() }
    @objc private func screenCameOn() { screenIsOff = false; refresh() }

    /// Draws the current state and sets the slowest tick that still keeps it right.
    private func refresh() {
        draw()
        let engine = focus.engine
        guard !screenIsOff, let beat = engine.beat, !(engine.isOpenEnded && settings.prefs.menuBarStyle == .icon) else { return stopTicking() }
        let step: TimeInterval = switch settings.prefs.menuBarStyle {
        case .seconds: 1
        case .minutes: 60
        case .icon: max(1, engine.planned / Double(Self.steps))
        }
        // Tick right after the moment the display changes.
        let left = beat.timeIntervalSinceNow
        let untilChange = left > 0 ? left.truncatingRemainder(dividingBy: step) : step - (-left).truncatingRemainder(dividingBy: step)
        stopTicking()
        let timer = DispatchSource.makeTimerSource(flags: step == 1 ? .strict : [], queue: .main)
        timer.schedule(wallDeadline: .now() + untilChange + 0.02, repeating: step, leeway: step == 1 ? .milliseconds(80) : .seconds(1))
        timer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.draw() } }
        timer.resume()
        ticker = timer
    }

    private func stopTicking() {
        ticker?.cancel()
        ticker = nil
    }

    private static let steps = 48

    private func draw() {
        guard let button = item.button else { return }
        let engine = focus.engine, now = Date.now
        let left = engine.remaining(at: now)

        let glyph: TimerCapsule.Glyph = switch engine.status {
        case .idle: .symbol("timer")
        case .paused: .symbol("pause.fill")
        case .overtime: .symbol("bell.fill")
        case .running where engine.isOpenEnded: .symbol("infinity")
        // In steps, so that it isn't drawn again for a change nobody can see.
        case .running: .ring(left: 1 - (engine.progress(at: now) * Double(Self.steps)).rounded(.down) / Double(Self.steps), isFocus: engine.phase == .focus)
        }
        let text = switch (engine.status, settings.prefs.menuBarStyle) {
        case (.idle, _), (_, .icon): ""
        case (_, .minutes) where engine.isOpenEnded: "\(Int(engine.elapsed(at: now) / 60))m"
        case (_, .seconds) where engine.isOpenEnded: engine.clock(at: now)
        case (.overtime, .minutes): "+\(Int(engine.overtime(at: now) / 60))m"
        case (.overtime, .seconds): DurationFormat.over(engine.overtime(at: now))
        case (_, .minutes): "\(Int((left / 60).rounded(.up)))m"
        case (_, .seconds): DurationFormat.clock(left)
        }

        // Touch only what changed: every change makes the menu bar redraw.
        let isDark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let face = Face(glyph: glyph, text: text, color: engine.isActive ? color() : nil, isDimmed: engine.status == .paused, ground: !isHighlighted ? .capsule : isDark ? .dark : .light)
        if face != shown {
            button.image = face.color.map { TimerCapsule.image(glyph, text: text, color: TimerCapsule.readable($0, on: face.ground), isDimmed: face.isDimmed, on: face.ground) }
                ?? NSImage(systemSymbolName: "timer", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        }
        shown = face
        let spoken = switch engine.status {
        case .idle: "Stint, ready"
        case _ where engine.isOpenEnded: "Stint, \(engine.phaseName), \(Int(engine.elapsed(at: now) / 60)) minutes so far"
        case .overtime: "Stint, \(engine.phase.name), \(Int(engine.overtime(at: now) / 60)) minutes over"
        default: "Stint, \(engine.phase.name), \(Int((left / 60).rounded(.up))) minutes left"
        }
        if spoken != lastSpoken { button.setAccessibilityLabel(spoken) }
        lastSpoken = spoken
    }

    private var lastSpoken = ""
}
