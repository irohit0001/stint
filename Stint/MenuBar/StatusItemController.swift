import AppKit

/// The menu bar item: a ring that empties and, if wanted, the time left.
final class StatusItemController: NSObject, NSStatusItemExpandedInterfaceDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let focus: FocusController
    private let settings: SettingsStore
    private let panel: TimerPanel
    private var ticker: (any DispatchSourceTimer)?
    private var tickLength: TimeInterval = 0
    private var shown: (symbol: String, step: Int, text: String) = ("", -1, "")
    private var screenIsOff = false
    private var rightClicks: Any?

    /// Where the popup hangs from.
    var button: NSStatusBarButton? { item.button }

    init(focus: FocusController, settings: SettingsStore, onPanel: @escaping (Bool) -> Void) {
        self.focus = focus
        self.settings = settings
        panel = TimerPanel()
        super.init()
        item.autosaveName = "Stint"
        #if DEBUG
        // A second timer in the menu bar would only confuse whoever is using the Mac during a test.
        if Paths.isTestRun { item.isVisible = UserDefaults.standard.bool(forKey: "visible") }
        #endif
        item.expandedInterfaceDelegate = self
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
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

    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) { panel.show(under: statusItem.button) }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) { panel.hide() }

    func togglePanel() {
        if panel.isShown { panel.close() } else { panel.show(under: item.button) }
    }

    #if DEBUG
    var panelForSnapshot: NSWindow? { panel.windowForSnapshot }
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
        guard !screenIsOff, let beat = engine.beat, !(engine.isStopwatch && settings.prefs.menuBarStyle == .icon) else { return stopTicking() }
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

        let symbol = switch engine.status {
        case .idle: "timer"
        case .paused: "pause.circle"
        case .overtime: "bell"
        case .running: engine.isStopwatch ? "stopwatch" : engine.phase == .focus ? "ring" : "ring.break"
        }
        let step = engine.status == .running ? Int((engine.progress(at: now) * Double(Self.steps)).rounded(.down)) : 0
        let text = switch (engine.status, settings.prefs.menuBarStyle) {
        case (.idle, _), (_, .icon): ""
        case (_, .minutes) where engine.isStopwatch: "\(Int(engine.elapsed(at: now) / 60))m"
        case (_, .seconds) where engine.isStopwatch: engine.clock(at: now)
        case (.overtime, .minutes): "+\(Int(engine.overtime(at: now) / 60))m"
        case (.overtime, .seconds): DurationFormat.over(engine.overtime(at: now))
        case (_, .minutes): "\(Int((left / 60).rounded(.up)))m"
        case (_, .seconds): DurationFormat.clock(left)
        }

        // Touch only what changed: every change makes the menu bar redraw.
        if symbol != shown.symbol || step != shown.step { button.image = image(symbol, step: step) }
        if text != shown.text {
            // A fixed width per number of digits keeps the neighbours from shuffling every second.
            if text.count != shown.text.count || symbol.isEmpty {
                let widest = String(text.map { $0.isNumber ? "0" : $0 })
                item.length = text.isEmpty ? NSStatusItem.variableLength : ceil((widest as NSString).size(withAttributes: [.font: button.font!]).width) + 32
            }
            button.title = text
        }
        let spoken = switch engine.status {
        case .idle: "Stint, ready"
        case _ where engine.isStopwatch: "Stint, \(engine.phaseName), \(Int(engine.elapsed(at: now) / 60)) minutes so far"
        case .overtime: "Stint, \(engine.phase.name), \(Int(engine.overtime(at: now) / 60)) minutes over"
        default: "Stint, \(engine.phase.name), \(Int((left / 60).rounded(.up))) minutes left"
        }
        if spoken != lastSpoken { button.setAccessibilityLabel(spoken) }
        lastSpoken = spoken
        shown = (symbol, step, text)
    }

    private var lastSpoken = ""

    private func image(_ symbol: String, step: Int) -> NSImage? {
        guard symbol.hasPrefix("ring") else {
            return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        }
        let left = 1 - Double(step) / Double(Self.steps)
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { @Sendable bounds in
            let circle = bounds.insetBy(dx: 2, dy: 2)
            NSColor.black.withAlphaComponent(0.3).setStroke()
            let track = NSBezierPath(ovalIn: circle)
            track.lineWidth = 2
            track.stroke()
            NSColor.black.set()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: bounds.midX, y: bounds.midY), radius: circle.width / 2, startAngle: 90, endAngle: 90 - 360 * left, clockwise: true)
            arc.lineWidth = 2
            arc.lineCapStyle = .round
            arc.stroke()
            // A solid middle means focus, an open ring means break.
            if symbol == "ring" { NSBezierPath(ovalIn: bounds.insetBy(dx: 5.5, dy: 5.5)).fill() }
            return true
        }
        image.isTemplate = true
        return image
    }
}
