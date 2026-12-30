import AppKit
import SwiftUI

/// A small note that a blocked app was put away. Goes by itself.
final class BlockNotice {
    private var window: GlassPanel?
    private var timer: Task<Void, Never>?

    func show(_ name: String, until end: Date?) {
        hide()
        let host = NSHostingView(rootView: Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(name) is blocked").font(.headline)
                Text(end.map { "Until \($0.formatted(date: .omitted, time: .shortened))" } ?? "During focus").foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(.orange)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .onGlass(radius: 20))
        let panel = GlassPanel(level: .statusBar)
        panel.contentView = host
        panel.ignoresMouseEvents = true
        if let area = NSScreen.main?.visibleFrame { panel.hang(from: NSPoint(x: area.midX, y: area.maxY - 40), size: host.fittingSize) }
        panel.present()
        window = panel
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.hide() }
        }
    }

    func hide() {
        timer?.cancel()
        window?.orderOut(nil)
        window = nil
    }

    #if DEBUG
    var windowForSnapshot: NSWindow? { window }
    #endif
}

/// Covers every screen during a break, if the user asked for that.
final class BreakScreen {
    private let focus: FocusController
    private let settings: SettingsStore
    private let history: HistoryStore
    private var windows: [NSWindow] = []

    private final class Cover: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    init(focus: FocusController, settings: SettingsStore, history: HistoryStore) {
        self.focus = focus
        self.settings = settings
        self.history = history
        focus.observe { [weak self] event in if event != .adjusted || focus.engine.isStopwatch { self?.update() } }
    }

    private func update() {
        // A break timed with the stopwatch only gets logged.
        let wanted = settings.prefs.fullScreenBreak && !focus.engine.isStopwatch && focus.engine.phase.isBreak && focus.engine.status == .running
        if wanted, windows.isEmpty { show() } else if !wanted, !windows.isEmpty { hide() }
    }

    func show() {
        for (index, screen) in NSScreen.screens.enumerated() {
            let window = Cover(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            window.contentView = NSHostingView(rootView: BreakView(showsControls: index == 0, hide: { [weak self] in self?.hide() }).environment(\.appModel, .shared).looksActiveInTests())
            window.level = .screenSaver
            window.isOpaque = false
            window.backgroundColor = .clear
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.setFrame(screen.frame, display: true)
            windows.append(window)
            if Paths.isTestRun { window.orderBeneathDesktop(); continue }
            window.orderFrontRegardless()
            if index == 0 { window.makeKey() }
        }
    }

    func hide() {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
    }

    #if DEBUG
    var windowForSnapshot: NSWindow? { windows.first }
    #endif
}
