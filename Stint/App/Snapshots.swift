#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Debug builds only. Launched with `-dataDirectory <temp> -snapshots <folder>`, Stint fills a throwaway
/// history, takes a picture of each of its own windows and quits. The windows stay beneath the desktop picture.
enum Snapshots {
    private static var folder = URL.temporaryDirectory
    private static var log: [String] = []

    static func run(into folder: URL) {
        Self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let wanted = UserDefaults.standard.string(forKey: "only")?.split(separator: ",").map(String.init)
        Task {
            sampleHistory()
            CalendarBridge.sample = { day in
                func item(_ title: String, _ from: Double, _ to: Double, _ color: NSColor) -> CalendarBridge.Item { .init(id: title, title: title, start: day.start + from * 3600, end: day.start + to * 3600, color: color) }
                return [item("Team check-in", 9.5, 10, .systemBlue), item("Lunch with Sam", 12, 13, .systemGreen), item("Planning call", 12.5, 14, .systemPurple)]
            }
            model.statusItem.togglePanel()
            await shoot(model.statusItem.panelForSnapshot, "warm-up")      // the capture service misses the first one
            model.statusItem.togglePanel()
            for mode in ["light", "dark"] where wanted?.contains(mode == "light" ? "dark" : "light") != true {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                if wanted == nil || wanted!.contains("panel") { await panels(mode) }
                if wanted == nil || wanted!.contains("popup") { await popups(mode) }
                if wanted == nil || wanted!.contains("open") { await openEnded(mode) }
                if wanted == nil || wanted!.contains("log") { await logs(mode) }
                if wanted == nil || wanted!.contains("goals") { await goals(mode) }
                if wanted == nil || wanted!.contains("capsule") { await capsules(mode) }
                if wanted == nil || wanted!.contains("main") { await mainPages(mode) }
                if wanted == nil || wanted!.contains("settings") { await settingsTabs(mode) }
                if wanted == nil || wanted!.contains("break") { await breakScreen(mode) }
                if wanted?.contains("clicks") == true { await clicks(mode) }
                if wanted?.contains("readme") == true { await readme(mode) }
            }
            try? (log + ["done"]).joined(separator: "\n").write(to: folder.appending(path: "log-\(Paths.support.lastPathComponent).txt"), atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    private static var model: AppModel { .shared }

    private static func panels(_ mode: String) async {
        model.focus.title = ""
        await panel("\(mode)-panel-1-idle")
        model.focus.title = "Write the launch email"
        model.focus.pick(model.history.categories[0].id)
        model.focus.start()
        model.focus.setRemaining(17 * 60 + 24)
        await panel("\(mode)-panel-2-focus")
        model.focus.discard()
        Paths.clockOffset = -25 * 60
        model.focus.start()
        Paths.clockOffset = 0
        model.focus.skip()
        model.focus.setRemaining(3 * 60 + 41)
        await panel("\(mode)-panel-3-break")
        model.focus.dismissReflection()
        model.focus.discard()
        model.focus.pick(nil)
    }

    /// The capsule in every state, larger than life, and the card that a click on it shows.
    private static func capsules(_ mode: String) async {
        let focus = model.focus
        var shown: [(String, NSImage)] = []
        func keep(_ name: String) { if let image = model.statusItem.button?.image { shown.append((name, image)) } }
        func card(_ name: String) async {
            model.statusItem.togglePanel()
            await shootOnPaper(model.statusItem.panelForSnapshot, "\(mode)-capsule-\(name)")
            model.statusItem.togglePanel()
        }
        func start(_ phase: Phase, _ minutes: Double, openEnded: Bool = false) {
            Paths.clockOffset = -minutes * 60
            focus.start(phase, openEnded: openEnded)
            Paths.clockOffset = 0
            focus.systemDidWake()
        }
        let usual = model.settings.prefs.menuBarStyle
        model.settings.prefs.menuBarStyle = .seconds
        keep("idle")
        for (index, category) in model.history.categories.enumerated() {
            focus.pick(category.id)
            start(.focus, Double(index + 1) * 5.2)
            keep(category.name)
            if index == 0 { await card("1-focus") }
        }
        focus.pause()
        keep("paused")
        await card("2-paused")
        focus.discard()
        start(.focus, 27.2)
        keep("over")
        focus.discard()
        start(.focus, 83.4, openEnded: true)
        keep("no limit")
        await card("3-open")
        focus.discard()
        focus.pick(nil)
        start(.shortBreak, 1.3)
        keep("break")
        await card("4-break")
        model.settings.prefs.menuBarStyle = .minutes
        keep("minutes")
        model.settings.prefs.menuBarStyle = .icon
        keep("ring only")
        model.settings.prefs.menuBarStyle = usual
        focus.discard()
        let sheet = VStack(alignment: .leading, spacing: 10) {
            ForEach(shown, id: \.0) { name, image in
                HStack(spacing: 14) {
                    Text(name).frame(width: 90, alignment: .trailing)
                    Image(nsImage: image).renderingMode(image.isTemplate ? .template : .original)
                }
            }
        }
        .foregroundStyle(.white).padding(20).background(LinearGradient(colors: [.indigo, .blue], startPoint: .leading, endPoint: .trailing))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 4
        if let image = renderer.nsImage, let data = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]) { try? data.write(to: folder.appending(path: "\(mode)-capsule-0-all.png")) }
    }

    /// The page with the daily goal, durations and categories, and the durations' name in the panel at its longest.
    private static func goals(_ mode: String) async {
        let usual = model.settings.prefs
        model.settings.prefs.presetID = usual.presets[1].id
        if var study = model.history.categories.dropFirst().first { study.presetID = usual.presets[1].id; model.history.save(study) }
        model.windows.showMain(.goals)
        await shoot(model.windows.windowsForSnapshots.main, "\(mode)-goals-1-page")
        model.windows.windowsForSnapshots.main?.setContentSize(NSSize(width: 860, height: 880))
        await shoot(model.windows.windowsForSnapshots.main, "\(mode)-goals-2-tall")
        model.windows.windowsForSnapshots.main?.close()
        await panel("\(mode)-goals-3-panel")
        model.settings.prefs.presets[1].name = "My Longest Durations"
        model.focus.prepare(.longBreak)
        await panel("\(mode)-goals-4-long")
        model.settings.prefs.presets[1].sessionsPerCycle = 12
        await panel("\(mode)-goals-5-dots")
        model.focus.prepare(.focus)
        model.settings.prefs = usual
    }

    /// The bar of the day, small in the panel and with its log in the window.
    private static func logs(_ mode: String) async {
        let navigation = model.windows.navigation
        // By then the morning's sessions are in.
        let before = Calendar.current.date(byAdding: .day, value: -2, to: navigation.today) ?? .now
        navigation.dayChanged(to: before)
        await panel("\(mode)-log-1-panel")
        model.windows.showMain(.timer)
        navigation.dayChanged(to: before)
        await shoot(model.windows.windowsForSnapshots.main, "\(mode)-log-2-page")
        for inOrder in [false, true] {
            Paths.defaults.set(inOrder, forKey: "logInOrder")
            navigation.showsLog = true
            try? await Task.sleep(for: .milliseconds(700))
            if let popover = NSApp.windows.first(where: { $0.isVisible && $0.className.contains("Popover") }) { await shoot(popover, "\(mode)-log-\(inOrder ? 4 : 3)-popover") } else { log.append("the log is not open") }
            navigation.showsLog = false
            try? await Task.sleep(for: .milliseconds(400))
        }
        model.windows.windowsForSnapshots.main?.close()
        navigation.dayChanged()
    }

    /// No time limit, in every place that shows it.
    private static func openEnded(_ mode: String) async {
        let focus = model.focus
        await panel("\(mode)-open-1-idle")
        focus.pick(model.history.categories[1].id)
        for (index, minutes) in [12.4, 83].enumerated() {
            Paths.clockOffset = -minutes * 60
            focus.start(.focus, openEnded: true, title: "Read chapter 4")
            Paths.clockOffset = 0
            focus.systemDidWake()
            await panel("\(mode)-open-\(index + 2)-focus")
        }
        Paths.clockOffset = -31 * 60
        focus.start(.shortBreak, openEnded: true)
        Paths.clockOffset = 0
        focus.systemDidWake()
        await panel("\(mode)-open-4-break")
        model.windows.showMain(.timer)
        await shoot(model.windows.windowsForSnapshots.main, "\(mode)-open-5-page")
        model.windows.windowsForSnapshots.main?.close()
        focus.stop()
        try? await Task.sleep(for: .milliseconds(600))
        await shootOnPaper(model.alerts.popup.windowForSnapshot, "\(mode)-open-6-logged")
        focus.dismissReflection()
        focus.pick(nil)
        focus.title = ""
    }

    private static func panel(_ name: String) async {
        model.statusItem.togglePanel(whole: true)
        await shootOnPaper(model.statusItem.panelForSnapshot, name)
        model.statusItem.togglePanel()
    }

    /// Everything the popup can say.
    private static func popups(_ mode: String) async {
        let focus = model.focus
        /// Starts a phase so long ago that it ended this many seconds back.
        func runOut(_ phase: Phase, _ seconds: Double, title: String = "") {
            Paths.clockOffset = -(model.settings.prefs.preset.duration(of: phase) + seconds)
            focus.start(phase, title: title)
            Paths.clockOffset = 0
            focus.systemDidWake()
        }
        func popup(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(600))
            await shootOnPaper(model.alerts.popup.windowForSnapshot, "\(mode)-popup-\(name)")
        }
        runOut(.focus, 42, title: "Write the launch email")
        await popup("1-focus-up")
        model.focus.keepGoing()
        await popup("2-kept-going")
        model.alerts.open()
        await popup("3-opened-again")
        focus.skip()
        await popup("4-focus-logged")
        focus.discard()
        runOut(.shortBreak, 5)
        await popup("5-break-up")
        focus.stop()
        await popup("6-break-logged")
        runOut(.focus, 3725, title: "Fix the sync bug")
        await popup("7-over-an-hour")
        model.focus.keepGoing()
        await popup("8-over-an-hour-small")
        focus.discard()
        // One digit more than there was room for when it opened.
        runOut(.focus, 598, title: "")
        focus.keepGoing()
        try? await Task.sleep(for: .seconds(3))
        await popup("11-ten-minutes-small")
        runOut(.focus, 3597)
        focus.keepGoing()
        try? await Task.sleep(for: .seconds(3))
        await popup("12-an-hour-small")
        focus.discard()
        runOut(.focus, 65, title: "Fix the sync bug")
        focus.stop()
        try? await Task.sleep(for: .seconds(5))
        await panel("\(mode)-panel-5-break-next")
        focus.dismissReflection()
        runOut(.focus, 3725, title: "Fix the sync bug")
        model.statusItem.togglePanel()
        await shootOnPaper(model.statusItem.panelForSnapshot, "\(mode)-panel-4-over")
        model.statusItem.togglePanel()
        focus.discard()
        focus.start(.focus, title: "")
        focus.systemWillSleep()
        await popup("9-away")
        focus.discard()
        model.settings.prefs.warnsBeforeEnd = true
        Paths.clockOffset = -(model.settings.prefs.preset.duration(of: .focus) - 110)
        focus.start(.focus, title: "")
        Paths.clockOffset = 0
        focus.systemDidWake()
        await popup("10-nearly-done")
        model.settings.prefs.warnsBeforeEnd = false
        focus.discard()
        model.blocker.notice.show("Example Chat", until: .now + 900)
        await shootOnPaper(model.blocker.notice.windowForSnapshot, "\(mode)-popup-blocked")
        model.blocker.notice.hide()
    }

    private static func mainPages(_ mode: String) async {
        for page in Page.allCases where page != .statistics { model.windows.showMain(page); await shoot(model.windows.windowsForSnapshots.main, "\(mode)-main-\(page.rawValue)") }
        let today = model.windows.navigation.day
        model.windows.navigation.day = Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        model.windows.showMain(.day)
        await shoot(model.windows.windowsForSnapshots.main, "\(mode)-main-yesterday")
        model.windows.navigation.day = today
        for span in Statistics.Span.allCases {
            model.windows.navigation.span = span
            model.windows.showMain(.statistics)
            await shoot(model.windows.windowsForSnapshots.main, "\(mode)-main-statistics-\(span.rawValue)")
        }
        model.windows.windowsForSnapshots.main?.close()
    }

    /// The photos in README.md.
    private static func readme(_ mode: String) async {
        let focus = model.focus
        func runOut(_ phase: Phase, _ seconds: Double, title: String = "") async {
            Paths.clockOffset = -(model.settings.prefs.preset.duration(of: phase) + seconds)
            focus.start(phase, title: title)
            Paths.clockOffset = 0
            focus.systemDidWake()
            try? await Task.sleep(for: .seconds(4))      // until the bell is still
        }
        func popup(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(600))
            await shootOnPaper(model.alerts.popup.windowForSnapshot, "\(mode)-readme-\(name)", canvas: NSSize(width: 460, height: 210))
        }
        focus.pick(model.history.categories[0].id)
        focus.start(.focus, title: "Write the launch email")
        focus.setRemaining(17 * 60 + 24)
        model.statusItem.togglePanel(whole: true)
        await shootOnPaper(model.statusItem.panelForSnapshot, "\(mode)-readme-panel", canvas: NSSize(width: 400, height: 460))
        model.statusItem.togglePanel()
        focus.discard()
        await runOut(.focus, 8, title: "Write the launch email")
        await popup("time-is-up")
        focus.keepGoing()
        try? await Task.sleep(for: .seconds(2))      // until it has shrunk
        await popup("still-going")
        focus.discard()
        await runOut(.shortBreak, 4)
        await popup("break-over")
        focus.discard()

        focus.start(.focus, title: "Write the launch email")
        focus.setRemaining(17 * 60 + 24)
        for page in Page.allCases {
            model.windows.navigation.span = .month
            model.windows.navigation.day = Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now
            model.windows.showMain(page)
            guard let window = model.windows.windowsForSnapshots.main else { continue }
            await shootOnPaper(window, "\(mode)-readme-\(page.rawValue)", canvas: NSSize(width: window.frame.width + 100, height: window.frame.height + 100))
        }
        // The log of a day that is over, so that it is full at any time.
        let navigation = model.windows.navigation
        navigation.dayChanged(to: Calendar.current.date(byAdding: .day, value: -2, to: .now) ?? .now)
        model.windows.showMain(.timer)
        Paths.defaults.set(false, forKey: "logInOrder")
        navigation.showsLog = true
        try? await Task.sleep(for: .milliseconds(700))
        if let popover = NSApp.windows.first(where: { $0.isVisible && $0.className.contains("Popover") }) { await shootOnPaper(popover, "\(mode)-readme-log", canvas: NSSize(width: popover.frame.width + 60, height: popover.frame.height + 60)) }
        navigation.showsLog = false
        navigation.dayChanged()
        model.windows.windowsForSnapshots.main?.close()
        focus.discard()
        focus.start(.focus, title: "Write the launch email")
        focus.setRemaining(17 * 60 + 24)
        model.statusItem.togglePanel()
        await shootOnPaper(model.statusItem.panelForSnapshot, "\(mode)-readme-card", canvas: NSSize(width: 400, height: 130))
        model.statusItem.togglePanel()
        focus.discard()
        focus.pick(nil)
    }

    /// Picks sidebar rows through the table itself, which runs the same code as a click.
    private static func clicks(_ mode: String) async {
        model.windows.showMain(.timer)
        guard let window = model.windows.windowsForSnapshots.main else { return }
        await shoot(window, "\(mode)-click-0")
        func table(in view: NSView?) -> NSTableView? { view as? NSTableView ?? view?.subviews.lazy.compactMap(table).first }
        guard let sidebar = table(in: window.contentView) else { return log.append("no sidebar table") }
        for row in [1, 3, 2, 0] {
            sidebar.selectRowIndexes([row], byExtendingSelection: false)
            await shoot(window, "\(mode)-click-\(row + 1)")
            log.append("row \(row), page is \(model.windows.navigation.page.rawValue)")
            if row == 2, var session = model.history.sessions(limit: 1).first {
                // An edit has to show up in the list that is already open.
                session.title = "Edited just now"
                session.categoryID = model.history.categories.last?.id
                session.rating = .focused
                model.history.save(session)
                await shoot(window, "\(mode)-click-3-edited")
                model.history.delete(session)
                await shoot(window, "\(mode)-click-3-deleted")
            }
        }
        window.close()
    }

    private static func settingsTabs(_ mode: String) async {
        model.settings.prefs.blocksApps = true
        model.settings.prefs.blocksSites = true
        model.settings.prefs.blockedSites = ["videos.example", "news.example/sport"]
        model.settings.prefs.blockedApps = [BlockedApp(id: "example.chat", name: "Example Chat"), BlockedApp(id: "example.games", name: "Example Games")]
        for tab in SettingsTab.allCases {
            model.windows.showSettings(tab)
            // Tall enough to show the long ones whole.
            if [.timer, .alerts, .blocking, .automation].contains(tab) { model.windows.windowsForSnapshots.settings?.setContentSize(NSSize(width: 720, height: 860)) }
            await shoot(model.windows.windowsForSnapshots.settings, "\(mode)-settings-\(tab.rawValue)")
        }
        model.windows.windowsForSnapshots.settings?.close()
        model.settings.prefs.blocksApps = false
        model.settings.prefs.blocksSites = false
    }

    private static func breakScreen(_ mode: String) async {
        model.focus.start(.shortBreak)
        model.breakScreen.show()
        await shoot(model.breakScreen.windowForSnapshot, "\(mode)-break")
        model.breakScreen.hide()
        model.focus.discard()
    }

    /// As the system shows it, glass included. An app may always capture its own windows.
    private static func capture(_ window: NSWindow) async throws -> CGImage {
        let content = try await SCShareableContent.currentProcess
        guard let target = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { throw CocoaError(.fileNoSuchFile) }
        let setup = SCStreamConfiguration()
        setup.width = Int(window.frame.width * 2)
        setup.height = Int(window.frame.height * 2)
        setup.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: setup)
    }

    /// The way people see it: over a page, with its shadow. Both windows are ours, so this needs no permission either.
    /// With a canvas, it sits in the middle of a plain backdrop of that size.
    private static func shootOnPaper(_ window: NSWindow?, _ name: String, canvas: NSSize? = nil) async {
        NSLog("shot %@", name)
        guard let window else { return log.append("\(name): no window") }
        if canvas != nil, let screen = NSScreen.screens.first?.frame { window.setFrameOrigin(NSPoint(x: (screen.midX - window.frame.width / 2).rounded(), y: (screen.midY - window.frame.height / 2).rounded())) }
        let area = canvas.map { window.frame.insetBy(dx: (window.frame.width - $0.width) / 2, dy: (window.frame.height - $0.height) / 2) } ?? window.frame.insetBy(dx: -6, dy: -6)
        let paper = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        paper.isReleasedWhenClosed = false
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let backdrop = LinearGradient(colors: isDark ? [Color(red: 0.16, green: 0.17, blue: 0.27), Color(red: 0.29, green: 0.19, blue: 0.27)] : [Color(red: 0.99, green: 0.89, blue: 0.80), Color(red: 0.80, green: 0.86, blue: 0.97)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
        if canvas != nil { paper.contentView = NSHostingView(rootView: backdrop) } else {
            paper.contentView = NSHostingView(rootView: Text(String(repeating: "What was open behind it. ", count: 60)).font(.title3).foregroundStyle(.primary.opacity(0.55)).padding(4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Color(nsColor: .textBackgroundColor)))
        }
        paper.setFrame(area, display: true)
        paper.ignoresMouseEvents = true
        paper.level = window.level
        paper.order(.below, relativeTo: window.windowNumber)
        defer { paper.orderOut(nil) }
        for _ in 1...5 {
            try? await Task.sleep(for: .milliseconds(450))
            guard let content = try? await SCShareableContent.currentProcess, let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { continue }
            let ours = content.windows.filter { [window.windowNumber, paper.windowNumber].contains(Int($0.windowID)) }
            guard ours.count == 2 else { continue }
            let setup = SCStreamConfiguration()
            setup.sourceRect = CGRect(x: area.minX, y: display.frame.height - area.maxY, width: area.width, height: area.height)
            setup.width = Int(area.width * 2)
            setup.height = Int(area.height * 2)
            setup.showsCursor = false
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: ours), configuration: setup) else { continue }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
            return
        }
        log.append("\(name): not captured")
    }

    /// If that fails, the window draws itself. Glass and blur then come out plain, because the system mixes those in later.
    private static func shoot(_ window: NSWindow?, _ name: String) async {
        NSLog("shot %@", name)
        try? await Task.sleep(for: .milliseconds(450))
        guard let window, let view = window.contentView?.superview ?? window.contentView else { return log.append("\(name): no window") }
        for _ in 1...4 {
            guard let image = try? await capture(window) else { try? await Task.sleep(for: .milliseconds(400)); continue }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
            return
        }
        log.append("\(name): not captured, drew itself")
        view.layoutSubtreeIfNeeded()
        guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return log.append("\(name): nothing to draw into") }
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
            NSColor.windowBackgroundColor.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        view.cacheDisplay(in: view.bounds, to: picture)
        do {
            try picture.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
        } catch { log.append("\(name): \(error)") }
    }

    /// Four months of believable work, the same every time.
    private static func sampleHistory() {
        struct Dice: RandomNumberGenerator { var state: UInt64 = 42; mutating func next() -> UInt64 { state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return state ^ (state >> 29) } }
        var dice = Dice()
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now), categories = model.history.categories
        let titles = ["Write the launch email", "Fix the sync bug", "Read chapter 4", "Quarterly plan", "Edit the video", "Practice Spanish", ""]
        for back in 0..<120 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            let weekend = calendar.isDateInWeekend(day)
            if back > 8, Int.random(in: 0..<10, using: &dice) < (weekend ? 7 : 1) { continue }
            var start = day + Double(Int.random(in: 8 * 60...10 * 60, using: &dice)) * 60
            for index in 0..<Int.random(in: weekend ? 1...3 : 3...9, using: &dice) {
                let early = Int.random(in: 0..<9, using: &dice) == 0
                let length = Double(early ? Int.random(in: 6...20, using: &dice) : [25, 25, 25, 50].randomElement(using: &dice)!) * 60
                if start + length > .now { break }
                let title = titles.randomElement(using: &dice)!
                model.history.save(Session(phase: .focus, title: title, categoryID: Int.random(in: 0..<5, using: &dice) == 0 ? nil : categories.randomElement(using: &dice)!.id, start: start, end: start + length, active: length, planned: early ? 1500 : length, completed: !early,
                                           note: Int.random(in: 0..<4, using: &dice) == 0 ? "Finished the first half, left a list for tomorrow" : "", rating: Rating.allCases.randomElement(using: &dice), updated: .now, device: "sample"))
                let rest = Double(index % 4 == 3 ? 15 : 5) * 60
                model.history.save(Session(phase: index % 4 == 3 ? .longBreak : .shortBreak, start: start + length, end: start + length + rest, active: rest, planned: rest, completed: true, updated: .now, device: "sample"))
                start += length + rest + Double([0, 0, 0, 20, 70].randomElement(using: &dice)!) * 60
            }
        }
        // Early yesterday, with breakfast in the middle.
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return }
        let start = yesterday + 6 * 3600
        model.history.save(Session(phase: .focus, title: "Plan the trip", categoryID: categories[2].id, start: start, end: start + 100 * 60, active: 40 * 60, planned: 2400, completed: true,
                                   pauses: [Pause(start: start + 20 * 60, end: start + 80 * 60)], updated: .now, device: "sample"))
    }
}
#endif
