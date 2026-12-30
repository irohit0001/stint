import AppKit
import SwiftUI

/// The window under the menu bar item. It takes typing without making Stint the active app,
/// so the app being worked in stays in front.
final class TimerPanel {
    private var window: GlassPanel?
    private var outsideClicks: Any?
    var onClose: (() -> Void)?
    /// Told when it appears and when it is gone.
    var onChange: ((Bool) -> Void)?

    var isShown: Bool { window != nil }

    /// While the timer runs, it opens as a small card, unless all of it is asked for.
    func show(under button: NSStatusBarButton?, whole: Bool = false) {
        guard window == nil else { return }
        let host = NSHostingController(rootView: PanelView(showsAll: whole || !AppModel.shared.focus.engine.isCounting, close: { [weak self] in self?.close() }).environment(\.appModel, .shared).looksActiveInTests())
        host.sizingOptions = .preferredContentSize
        #if DEBUG
        let window = Paths.isTestRun ? FrontGlassPanel(takesKeyboard: true, level: .popUpMenu) : GlassPanel(takesKeyboard: true, level: .popUpMenu)
        #else
        let window = GlassPanel(takesKeyboard: true, level: .popUpMenu)
        #endif
        window.contentViewController = host
        window.onDismiss = { [weak self] in self?.close() }
        self.window = window

        host.view.layoutSubtreeIfNeeded()
        let size = host.view.fittingSize
        window.hang(from: GlassPanel.hook(under: button), size: size)
        window.present()
        if window.canBecomeKey { window.makeKey() }
        onChange?(true)

        // Clicks in other apps close it, as with any menu. In a test they are someone's who is just using the Mac.
        if !Paths.isTestRun { outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        } }
    }

    /// Closes it from our side, and lets the menu bar know.
    func close() {
        hide()
        onClose?()
    }

    func hide() {
        guard let window else { return }
        self.window = nil
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        window.orderOut(nil)
        window.contentViewController = nil       // stops its clock and frees its views
        onChange?(false)
    }

    #if DEBUG
    var windowForSnapshot: NSWindow? { window }
    #endif
}
