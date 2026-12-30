import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel { .shared }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        model.start()

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(fallingAsleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(awake), name: NSWorkspace.didWakeNotification, object: nil)
        // Someone else logged in, or a locked screen, means the user has left, just as sleep does.
        workspace.addObserver(self, selector: #selector(leaving), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(awake), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let system = DistributedNotificationCenter.default()
        system.addObserver(self, selector: #selector(leaving), name: .init("com.apple.screenIsLocked"), object: nil)
        system.addObserver(self, selector: #selector(returning), name: .init("com.apple.screenIsUnlocked"), object: nil)

        if model.settings.prefs.keepsDockIcon { NSApp.setActivationPolicy(.regular) }
        #if DEBUG
        if let folder = UserDefaults.standard.string(forKey: "snapshots") { return Snapshots.run(into: URL(filePath: folder)) }
        if let what = UserDefaults.standard.string(forKey: "hold") { return Checks.hold(what) }
        if let file = UserDefaults.standard.string(forKey: "soak") { return Checks.soak(writingTo: URL(filePath: file)) }
        if let file = UserDefaults.standard.string(forKey: "checks") { return Checks.run(writingTo: URL(filePath: file)) }
        #endif
        if !Paths.isTestRun, !model.settings.defaults.bool(forKey: "welcomed") {
            model.settings.defaults.set(true, forKey: "welcomed")
            model.windows.showMain(.timer)
        }
    }

    @objc private func leaving() {
        model.focus.systemWillSleep()
        model.alerts.macIsLocking()
    }

    @objc private func fallingAsleep() {
        leaving()
        model.alerts.ringer.stop()      // or it would go on ringing when the lid is opened
    }

    /// Awake is not back yet: behind the lock screen, only unlocking is.
    @objc private func awake() { if !Machine.isLocked { returning() } }

    @objc private func returning() {
        model.focus.systemDidWake()
        model.sync.pull()
    }

    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach(model.open) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { model.windows.showMain(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Commitment mode refuses a quit from the user, but never holds up a restart or shutdown.
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))
        if !model.focus.canInterrupt, reason == nil {
            NSSound.beep()
            model.windows.showMain(.timer)
            return .terminateCancel
        }
        let wasActive = model.focus.engine.isActive
        model.focus.applicationWillQuit()
        guard wasActive else { return .terminateNow }
        // Give blocked tabs and the Slack status a moment to go back to normal.
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    // MARK: Menu commands

    @objc func showTimer() { model.windows.showMain(.timer) }
    @objc func showDay() { model.windows.showMain(.day) }
    @objc func showHistory() { model.windows.showMain(.history) }
    @objc func showStatistics() { model.windows.showMain(.statistics) }
    @objc func showGoals() { model.windows.showMain(.goals) }
    @objc func showSettings() { model.windows.showSettings() }
    @objc func toggleTimer() { model.focus.toggle() }
    @objc func skipPhase() { model.focus.skip() }
    @objc func stopTimer() { model.focus.stop() }
    @objc func extendTimer() { model.focus.extend(minutes: 5) }
    @objc func startBreak() { model.focus.start(.shortBreak) }
    @objc func startOpenBreak() { model.focus.start(.shortBreak, openEnded: true) }
    @objc func startOpenFocus() { model.focus.start(.focus, openEnded: true) }
    @objc func removeLimit() { model.focus.removeLimit() }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let focus = model.focus, engine = focus.engine
        switch item.action {
        case #selector(toggleTimer):
            item.title = switch engine.status {
            case .idle: "Start \(engine.phaseName)"
            case .running: focus.endsOnToggle ? "End Break" : "Pause"
            case .paused: "Resume"
            case .overtime: engine.phase == .focus ? "Start Break" : "Start Focus"
            }
            return engine.status != .running || focus.canInterrupt
        case #selector(skipPhase):
            item.title = engine.phase == .focus ? "Finish and Take a Break" : "Skip Break"
            return focus.canSkip
        case #selector(stopTimer): return engine.isActive && focus.canInterrupt
        case #selector(extendTimer): return focus.canExtend
        case #selector(removeLimit): return focus.canExtend && focus.canInterrupt
        case #selector(startOpenFocus): return focus.canInterrupt && !(engine.isActive && engine.isOpenEnded && engine.phase == .focus)
        case #selector(startOpenBreak): return focus.canInterrupt && !(engine.isActive && engine.isOpenEnded && engine.phase.isBreak)
        case #selector(startBreak): return focus.canInterrupt && !engine.phase.isBreak || engine.status == .idle
        default: return true
        }
    }
}
