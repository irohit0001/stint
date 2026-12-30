import AppKit
import SwiftUI

/// The small window that says time is up. It hangs under the menu bar item, over everything else, and never takes
/// the keyboard. Once the user keeps going it shrinks to a pill with the running time.
final class Popup {
    private var window: GlassPanel?
    /// Where it hangs from: the menu bar item, or wherever the user put it. Close to an edge the full card
    /// moves over to stay on the screen, and the pill goes back.
    private var hook = NSPoint.zero
    /// It stays where the user dragged it, for as long as Stint runs.
    private var wasMoved = false
    private var settling: Task<Void, Never>?

    /// A click counts even though the window never comes to the front.
    private final class Host<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    /// `apply` makes the actual change, so that the window can make room for it first.
    func change(to card: AlertCenter.Card?, _ apply: () -> Void) {
        settling?.cancel()
        guard let card else {
            hide()
            return apply()
        }
        let size = NSHostingView(rootView: PopupView(card: card)).fittingSize
        // The menu bar item may have moved since, or a display come or gone.
        if !wasMoved || !GlassPanel.screens.contains(where: { GlassPanel.isOn($0, hook) }) {
            hook = GlassPanel.hook(under: AppModel.shared.statusItem?.button)
            wasMoved = false
        }
        guard let window else {
            apply()
            return open(size)
        }
        // Room for the old and the new one while one turns into the other, then only what is needed.
        window.hang(from: hook, size: NSSize(width: max(size.width, window.frame.width), height: max(size.height, window.frame.height)))
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .smooth(duration: 0.35), apply)
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.45))
            if !Task.isCancelled { self?.shrink(window, to: size) }
        }
    }

    /// Usually this only takes away empty edges. If the glass also has to move, it slides.
    private func shrink(_ window: GlassPanel, to size: NSSize) {
        let goal = GlassPanel.frame(from: hook, size: size, screens: GlassPanel.screens)
        if goal.midX == window.frame.midX, goal.maxY == window.frame.maxY { return window.setFrame(goal, display: true) }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; window.animator().setFrame(goal, display: true) }
    }

    private func open(_ size: NSSize) {
        let window = GlassPanel(level: .statusBar)
        let host = Host(rootView: CurrentCard(moved: { [weak self] in self?.moved() }))
        host.sizingOptions = []
        window.contentView = host
        window.hang(from: hook, size: size)
        window.alphaValue = 0
        window.present()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; window.animator().alphaValue = 1 }
        self.window = window
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.4))
            guard let self, self.window === window else { return }
            // Animations stand still while the display is off, and then it has to be there when the user is back.
            window.alphaValue = 1
            // Right after launch the menu bar item had no place yet.
            guard !wasMoved else { return }
            hook = GlassPanel.hook(under: AppModel.shared.statusItem?.button)
            window.hang(from: hook, size: window.frame.size)
        }
    }

    private func hide() {
        guard let window else { return }
        self.window = nil
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; window.animator().alphaValue = 0 } completionHandler: {
            MainActor.assumeIsolated {
                window.orderOut(nil)
                window.contentView = nil      // stops its clock
            }
        }
    }

    private func moved() {
        guard let window else { return }
        let place = GlassPanel.frame(from: hook, size: window.frame.size, screens: GlassPanel.screens)
        guard hypot(window.frame.minX - place.minX, window.frame.minY - place.minY) > 3 else { return }      // only a click
        hook = NSPoint(x: window.frame.midX, y: window.frame.maxY)
        wasMoved = true
    }

    #if DEBUG
    var windowForSnapshot: NSWindow? { window }
    var isMoved: Bool { wasMoved }

    /// As if someone dragged it there.
    func drag(to top: NSPoint) {
        guard let window else { return }
        window.setFrameOrigin(NSPoint(x: top.x - window.frame.width / 2, y: top.y - window.frame.height))
        moved()
    }
    #endif
}

private struct CurrentCard: View {
    @Environment(\.appModel) private var model
    @State private var isScreenOn = CGDisplayIsAsleep(CGMainDisplayID()) == 0
    let moved: () -> Void

    var body: some View {
        let workspace = NSWorkspace.shared.notificationCenter
        ZStack(alignment: .top) { if let card = model.alerts.card { PopupView(card: card, moved: moved) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // It may wait for hours. Its clock doesn't have to run while the screen is off.
            .environment(\.isInSight, isScreenOn)
            .onReceive(workspace.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in isScreenOn = false }
            .onReceive(workspace.publisher(for: NSWorkspace.screensDidWakeNotification)) { _ in isScreenOn = true }
    }
}

struct PopupView: View {
    let card: AlertCenter.Card
    var moved: () -> Void = {}
    @Environment(\.appModel) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var phase: Phase { model.focus.engine.phase }
    private var tint: Color { phase.tint(model.history.category(model.focus.categoryID)) }

    var body: some View {
        ZStack(alignment: .top) {
            if card == .over { pill.transition(.opacity) } else { full.transition(.opacity.animation(.easeOut(duration: 0.15))) }
        }
        .contentShape(.rect)
        .gesture(WindowDragGesture().onEnded { _ in moved() })
        .allowsWindowActivationEvents(true)
        .onGlass(radius: card == .over ? 17 : 26)
        .environment(\.appearsActive, true)      // its colours would go grey, because the window never has the keyboard
    }

    /// The time past the end, counting up.
    private var clock: some View { Ticking(engine: model.focus.engine) { Text(model.focus.engine.clock(at: $0)).monospacedDigit() } }

    // MARK: Small

    private var pill: some View {
        HStack(spacing: 7) {
            Image(systemName: phase.symbol).foregroundStyle(tint)
            clock
        }
        .font(.body.weight(.medium))
        .fixedSize()      // it grows with the time, into the empty edge around it
        .padding(.horizontal, 13)
        .frame(height: 34)
        .contentShape(.capsule)
        .simultaneousGesture(TapGesture().onEnded { model.alerts.open() })
        .help(phase == .focus ? "Focus time is up. Click to start your break or stop." : "Your break is over. Click to start focus or stop.")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(phase == .focus ? "Focus time is up" : "Break is over")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.alerts.open() }
    }

    // MARK: Full size

    private var full: some View {
        let words = words
        return VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: words.symbol)
                    .font(.title3.weight(.medium)).foregroundStyle(tint)
                    // Only a few times: while it moves, SwiftUI redraws at full speed (9% CPU instead of 1%).
                    .symbolEffect(.wiggle, options: .repeat(.periodic(4, delay: 0.8)), isActive: model.alerts.ringer.isRinging && !reducesMotion)
                    .frame(width: 40, height: 40).background(tint.opacity(0.16), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(words.title).font(.headline)
                    Text(words.detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if card == .timeUp { clock.font(.system(size: 28, weight: .light)).fixedSize() }
            }
            if let first = words.buttons.first {
                HStack(spacing: 8) {
                    let main = model.focus.engine.buttonTint(model.history.category(model.focus.categoryID)).asButton(scheme)
                    button(first, fill: main.fill, label: main.label)
                    if asksForBreak { openBreak }
                    ForEach(words.buttons.dropFirst(), id: \.title) { button($0, fill: .primary.opacity(0.1), label: .primary) }
                }
            }
        }
        .padding(16)
        .frame(width: 356)
    }

    private var asksForBreak: Bool { phase == .focus && (card == .timeUp || card == .over) }

    /// For a break that takes as long as it takes.
    private var openBreak: some View {
        Button(action: once { model.focus.start(.shortBreak, stopwatch: true) }) {
            Image(systemName: "stopwatch").font(.body.weight(.medium)).frame(width: 30, height: 30).background(.primary.opacity(0.1), in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).help("Start a break with the stopwatch").accessibilityLabel("Start a break with the stopwatch")
    }

    private struct Answer {
        let title: String
        let action: () -> Void
    }

    private var words: (symbol: String, title: String, detail: String, buttons: [Answer]) {
        let focus = model.focus, isFocus = phase == .focus
        switch card {
        case .timeUp, .over:
            let detail = isFocus ? (focus.title.isEmpty ? "Counting until you stop" : focus.title) : (focus.title.isEmpty ? "Ready when you are" : "Next: \(focus.title)")
            return ("bell.fill", isFocus ? "Focus time is up" : "Break is over", detail, [
                Answer(title: isFocus ? "Start Break" : "Start Focus") { focus.skip() },
                Answer(title: isFocus ? "Keep Going" : "Keep Resting") { focus.keepGoing() },
                Answer(title: "Stop") { focus.stop() },
            ])
        case .away:
            let left = DurationFormat.short(max(60, focus.engine.remaining(at: .now)))
            let toGo = focus.engine.isStopwatch ? "" : " with \(left) to go"
            return ("pause.fill", "Focus is paused", focus.engine.pauses.last.map { "You left at \($0.start.formatted(date: .omitted, time: .shortened))\(toGo)" } ?? "\(left) left", [
                Answer(title: "Resume") { focus.resume() },
                Answer(title: "I Was Working") { focus.countTimeAway() },
            ] + (focus.canInterrupt ? [Answer(title: "Stop") { focus.stop() }] : []))
        case .nearlyDone:
            return ("hourglass", "2 minutes left", focus.title.isEmpty ? "Then it's time for a break." : focus.title, [Answer(title: "Add 5 Minutes") { focus.extend(minutes: 5) }])
        case .logged(let what, let next):
            return ("checkmark", what, next, [])
        }
    }

    private func button(_ answer: Answer, fill: Color, label: Color) -> some View {
        Button(action: once(answer.action)) {
            Text(answer.title).font(.body.weight(.medium)).foregroundStyle(label).lineLimit(1).fixedSize()
                .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 30)
                .background(fill, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
