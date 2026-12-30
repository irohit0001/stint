import AppKit
import SwiftUI

/// A floating piece of glass: the timer under the menu bar, the popup when time is up, a short note.
///
/// Glass draws a soft shadow around itself. The window leaves room for that, and has no shadow of its own:
/// the system's follows everything that is drawn, so it would trace the square where the soft one is cut off.
class GlassPanel: NSPanel {
    /// Room around the glass. The little above it doubles as the gap to the menu bar.
    static let margins = EdgeInsets(top: 6, leading: 30, bottom: 40, trailing: 30)

    /// For a press of Escape, or a click beside the glass.
    var onDismiss: (() -> Void)?
    private let takesKeyboard: Bool

    init(takesKeyboard: Bool = false, level: NSWindow.Level) {
        self.takesKeyboard = takesKeyboard
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    /// A test never takes the keyboard from whoever is using the Mac.
    override var canBecomeKey: Bool { takesKeyboard && !Paths.isTestRun }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown, !glass.contains(event.locationInWindow) { onDismiss?() } else { super.sendEvent(event) }
    }

    private var glass: NSRect {
        let edges = Self.margins
        return NSRect(x: edges.leading, y: edges.bottom, width: frame.width - edges.leading - edges.trailing, height: frame.height - edges.top - edges.bottom)
    }

    typealias Screen = (frame: NSRect, visible: NSRect)
    static var screens: [Screen] { NSScreen.screens.map { ($0.frame, $0.visibleFrame) } }

    /// The point to hang from: right under the menu bar item.
    static func hook(under button: NSStatusBarButton?) -> NSPoint {
        hook(under: button?.window.map { $0.convertToScreen(button!.convert(button!.bounds, to: nil)) }, screens: screens)
    }

    static func hook(under item: NSRect?, screens: [Screen]) -> NSPoint {
        let area = (screens.first { screen in item.map { screen.frame.intersects($0) } ?? false } ?? screens.first)?.visible ?? .zero
        // Right after launch the item has no place in the menu bar yet. Until it does, the corner will do.
        guard let item, item.midY > area.midY else { return NSPoint(x: area.maxX - 1, y: area.maxY) }
        return NSPoint(x: item.midX, y: min(item.minY, area.maxY))
    }

    /// Whether a point to hang from is on one of the screens.
    static func isOn(_ screen: Screen, _ hook: NSPoint) -> Bool { screen.frame.contains(NSPoint(x: hook.x, y: hook.y - 1)) }

    /// A window with its top edge centred on the hook, moved as far as it takes to keep all of the glass on the screen.
    static func frame(from hook: NSPoint, size: NSSize, screens: [Screen]) -> NSRect {
        let area = (screens.first { isOn($0, hook) } ?? screens.first)?.visible ?? .zero, gap = 8.0
        let x = min(max((hook.x - size.width / 2).rounded(), area.minX + gap - margins.leading), area.maxX - gap + margins.trailing - size.width)
        let y = max(min(hook.y, area.maxY) - size.height, area.minY + gap - margins.bottom)
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    func hang(from hook: NSPoint, size: NSSize) { setFrame(Self.frame(from: hook, size: size, screens: Self.screens), display: true) }

    /// Test windows stay out of sight.
    func present() { if Paths.isTestRun { orderBeneathDesktop() } else { orderFrontRegardless() } }
}

extension View {
    /// Glass behind the content rather than around it. Content inside glass has its colours remixed by
    /// the system, which turned an orange button pale yellow in dark mode.
    func onGlass(radius: CGFloat, isDark: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous), margins = GlassPanel.margins
        return background { Color.clear.glassEffect(isDark ? .regular.tint(.black.opacity(0.7)) : .regular, in: shape).transformEnvironment(\.colorScheme) { if isDark { $0 = .dark } } }
            .padding(margins)
            .background {
                // Glass in a window without the keyboard has no shadow, so this adds one. It is cut out under the glass,
                // which would show it, and fades towards the top, where the window ends.
                shape.fill(.black).shadow(color: .black.opacity(0.28), radius: 12, y: 5).overlay { shape.blendMode(.destinationOut) }.compositingGroup()
                    .padding(margins)
                    .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: margins.top); Color.black } }
            }
    }
}

#if DEBUG
/// For photos of the panel: drawn as the window with the keyboard is, which a test never has.
final class FrontGlassPanel: GlassPanel {
    @objc(hasKeyAppearance) func looksKey() -> Bool { true }
    @objc(_hasKeyAppearance) func looksKeyToo() -> Bool { true }
    @objc(hasMainAppearance) func looksMain() -> Bool { true }
    @objc(_hasActiveAppearance) func looksActive() -> Bool { true }
    @objc(_hasActiveControls) func hasActiveControls() -> Bool { true }

    override var isKeyWindow: Bool { true }

    override func present() {
        super.present()
        becomeKey()
        perform(Selector(("acquireKeyAppearance")))
    }
}

/// For the check of where the keyboard goes: an app window that behaves as if it had it.
final class FrontWindow: NSWindow {
    override var isKeyWindow: Bool { true }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        becomeKey()
    }
}
#endif
