import AppKit
import SwiftUI

/// The running timer in the menu bar, drawn like the Clock app's: a dark capsule with a ring and the time in one colour.
enum TimerCapsule {
    enum Glyph: Equatable {
        /// What is left of the ring, from 0 to 1. A dot in the middle means focus, an open ring a break.
        case ring(left: Double, isFocus: Bool)
        case symbol(String)
    }

    /// What it stands on: its own black capsule, or the highlight that macOS puts behind an open item. Never both, which would look like a capsule in a capsule.
    enum Ground { case capsule, dark, light }

    private static let height = 24.0
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)

    static func image(_ glyph: Glyph, text: String, color: NSColor, isDimmed: Bool, on ground: Ground = .capsule) -> NSImage {
        let words = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        // All digits are equally wide, so the capsule only changes size with their number.
        let width = text.isEmpty ? height + 4 : 8 + 14 + 6 + ceil(words.size().width) + 9
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { bounds in
            if ground == .capsule {
                NSColor.black.withAlphaComponent(0.82).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: height / 2, yRadius: height / 2).fill()
            }
            NSGraphicsContext.current?.cgContext.setAlpha(isDimmed ? 0.7 : 1)
            let box = NSRect(x: text.isEmpty ? (width - 14) / 2 : 8, y: (height - 14) / 2, width: 14, height: 14)
            switch glyph {
            case .ring(let left, let isFocus): drawRing(in: box, left: left, isFocus: isFocus, color: color)
            case .symbol(let name):
                if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 12, weight: .bold).applying(.init(paletteColors: [color]))) {
                    symbol.draw(in: NSRect(x: box.midX - symbol.size.width / 2, y: box.midY - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height))
                }
            }
            // Centred on the digits, which are as tall as capitals.
            words.draw(at: NSPoint(x: box.maxX + 6, y: (height - font.capHeight) / 2 + font.descender))
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func drawRing(in box: NSRect, left: Double, isFocus: Bool, color: NSColor) {
        let line = 2.25, circle = box.insetBy(dx: line / 2, dy: line / 2)
        let track = NSBezierPath(ovalIn: circle)
        track.lineWidth = line
        color.withAlphaComponent(0.35).setStroke()
        track.stroke()
        color.set()
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: box.midX, y: box.midY), radius: circle.width / 2, startAngle: 90, endAngle: 90 - 360 * left, clockwise: true)
        arc.lineWidth = line
        arc.lineCapStyle = .round
        arc.stroke()
        if isFocus { NSBezierPath(ovalIn: box.insetBy(dx: 4.75, dy: 4.75)).fill() }
    }

    /// The colour as it looks in dark mode, made lighter if it would be hard to read on black. On a light ground, the other way round.
    /// A highlight is grey and not black or white, so there it takes more.
    static func readable(_ color: Color, on ground: Ground = .capsule) -> NSColor {
        let isLight = ground == .light, enough = ground == .capsule ? 5.5 : 7.5
        var fixed = isLight ? NSColor.black : .white
        NSAppearance(named: isLight ? .aqua : .darkAqua)?.performAsCurrentDrawingAppearance { fixed = NSColor(color).usingColorSpace(.sRGB) ?? fixed }
        for _ in 0..<16 where (isLight ? 21 / contrastOnBlack(fixed) : contrastOnBlack(fixed)) < enough { fixed = fixed.blended(withFraction: 0.12, of: isLight ? .black : .white) ?? fixed }
        return fixed
    }

    static func contrastOnBlack(_ color: NSColor) -> Double {
        func linear(_ part: CGFloat) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return (0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent) + 0.05) / 0.05
    }
}
