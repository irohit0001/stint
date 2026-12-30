import AppKit
import SwiftUI

extension Palette {
    /// A dot that keeps its colour inside menus, where symbols are drawn in one colour.
    var dot: Image {
        let fill = NSColor(color)
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { @Sendable bounds in
            fill.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        return Image(nsImage: image)
    }
}

/// Chart fills are a little darker in dark mode: at full brightness Apple's dark orange and teal
/// glare as large bars. With this, the starter categories pass the colour-blindness and contrast
/// checks against each other in both modes.
func chartFill(_ color: Color, _ scheme: ColorScheme) -> Color { scheme == .dark ? color.mix(with: .black, by: 0.18, in: .device) : color }

extension Color {
    /// This colour as a button: deepened just enough to carry white text, or with black text if it is too light for that.
    func asButton(_ scheme: ColorScheme) -> (fill: Color, label: Color) {
        var values = EnvironmentValues()
        values.colorScheme = scheme
        let own = resolve(in: values)
        let start = NSColor(srgbRed: CGFloat(own.red), green: CGFloat(own.green), blue: CGFloat(own.blue), alpha: 1)
        for step in 0...5 {
            // Richer as well as darker, because mixing in black alone turns orange brown.
            let fill = Color(nsColor: NSColor(colorSpace: .sRGB, hue: start.hueComponent, saturation: min(1, start.saturationComponent + 0.06 * Double(step)),
                                              brightness: start.brightnessComponent - 0.035 * Double(step), alpha: 1))
            let tone = fill.resolve(in: values)
            let light = 0.2126 * tone.linearRed + 0.7152 * tone.linearGreen + 0.0722 * tone.linearBlue
            if 1.05 / (light + 0.05) >= 3 { return (fill, .white) }
        }
        return (self, .black)
    }
}

/// A slim bar for a share of something. Drawn here because the system's loses its colour in inactive windows.
struct ShareBar: View {
    let value: Double
    let color: Color

    var body: some View {
        GeometryReader { area in
            Capsule().fill(color.opacity(0.18))
            if value > 0 { Capsule().fill(color).frame(width: max(area.size.height, area.size.width * min(1, value))) }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// Several shares of one whole in a slim bar, with a gap between them.
struct SplitBar: View {
    struct Piece: Identifiable { let id: DayLog.Part.Kind; let value: Double; let color: Color }

    let pieces: [Piece]
    /// What the whole width stands for. More than that fills it.
    let whole: Double
    var height: CGFloat = 8
    private let gap: CGFloat = 1.5

    var body: some View {
        let sum = pieces.reduce(0) { $0 + $1.value }, scale = max(whole, sum, 1)
        GeometryReader { area in
            // The gaps come out of the pieces, so that the end of the last one is where it should be.
            HStack(spacing: gap) {
                ForEach(pieces) { piece in Rectangle().fill(piece.color).frame(width: max(2, area.size.width * piece.value / scale - (piece.id == pieces.last?.id ? 0 : gap))) }
            }
            .clipShape(.capsule)
        }
        .frame(height: height)
        .background(.primary.opacity(0.1), in: .capsule)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

extension Phase {
    func tint(_ category: Category?) -> Color { tint(category?.color) }
}

extension TimerEngine {
    /// The colour of what the main button starts: past the end, that is the next phase.
    func buttonTint(_ category: Category?) -> Color { (status == .overtime ? phase == .focus ? .shortBreak : .focus : phase).tint(category) }
}

/// For buttons that turn into another one when pressed. Without it, a double-click on "Start" would also press "Pause".
func once(_ action: @escaping () -> Void) -> () -> Void {
    {
        if let event = NSApp.currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown, event.clickCount > 1 { return }
        action()
    }
}

/// The keyboard starts on nothing. With keyboard navigation turned on, macOS would otherwise outline the first control
/// as soon as a page opens, or when a field goes away while someone is in it. Tab goes on to the first control.
private struct QuietStart<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    @FocusState private var isAtStart: Bool?

    func body(content: Content) -> some View {
        content
            .background(alignment: .topLeading) { Color.clear.frame(width: 1, height: 1).focusable().focusEffectDisabled().focused($isAtStart, equals: true).accessibilityHidden(true) }
            .defaultFocus($isAtStart, true)
            // The panel hands out the keyboard before it asks for the default.
            .task(id: trigger) { isAtStart = true }
    }
}

extension View {
    func startsWithoutFocus(again trigger: some Equatable = 0) -> some View { modifier(QuietStart(trigger: trigger)) }

    /// Tells the checks where this is, so that they can click on it.
    @ViewBuilder func checked(_ name: String) -> some View {
        #if DEBUG
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if Paths.isTestRun { Checks.spots[name] = $0 } }
        #else
        self
        #endif
    }
}

extension EnvironmentValues {
    /// False while the window is covered, minimised or in another space.
    @Entry var isInSight = true
}

/// Rebuilds its content once a second while the timer counts and the window can be seen, and not at all otherwise.
struct Ticking<Content: View>: View {
    let engine: TimerEngine
    @ViewBuilder let content: (Date) -> Content
    @Environment(\.isInSight) private var isInSight

    var body: some View {
        if isInSight, let beat = engine.beat {
            // Lined up with the end, so the digits change exactly when a second is over.
            TimelineView(.periodic(from: beat - 86_400, by: 1)) { content(max($0.date, .now)) }
        } else {
            content(.now)
        }
    }
}
