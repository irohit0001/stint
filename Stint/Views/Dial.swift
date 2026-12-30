import AppKit
import SwiftUI

/// The timer as a kitchen timer: once round is 60 minutes. Drag the handle to set or change the time.
/// Without a time limit it fills up instead, and there is nothing to set.
struct Dial: View {
    let focus: FocusController
    let tint: Color
    var size: CGFloat = 210

    @State private var dragged: Double?       // minutes under the pointer
    @State private var lastAngle: Double?
    @State private var isHovering = false

    private var canDrag: Bool { !focus.engine.isOpenEnded && canChange }
    private var canChange: Bool { focus.engine.status == .idle || focus.engine.status == .overtime || focus.canInterrupt }

    var body: some View {
        Ticking(engine: focus.engine) { now in
            let minutes = dragged ?? (focus.engine.isOpenEnded ? focus.engine.elapsed(at: now) : focus.engine.remaining(at: now)) / 60
            // The digits are part of the drawing. As views of their own they made SwiftUI lay out the whole page every second.
            Canvas { context, canvas in
                draw(context, canvas, minutes: minutes)
                write(context, canvas, dragged.map { DurationFormat.clock($0 * 60) } ?? focus.engine.clock(at: now), caption(now))
            }
        }
        .frame(width: size, height: size)
        .contentShape(.circle)
        .gesture(drag, isEnabled: canDrag)
        .onHover { isHovering = $0 }
        .accessibilityElement()
        .accessibilityLabel(focus.engine.phaseName)
        .accessibilityValue(focus.engine.isOpenEnded ? "\(Int(focus.engine.elapsed(at: .now) / 60)) minutes so far" : "\(Int((focus.engine.remaining(at: .now) / 60).rounded(.up))) minutes")
        .accessibilityAdjustableAction { direction in
            focus.setRemaining((focus.engine.remaining(at: .now) + (direction == .increment ? 60 : -60)).rounded())
        }
    }

    private func caption(_ now: Date) -> String {
        if dragged != nil { return "Until \((now + (dragged ?? 0) * 60).formatted(date: .omitted, time: .shortened))" }
        switch focus.engine.status {
        case .idle: return focus.engine.isOpenEnded ? "No time limit" : focus.engine.phaseName
        case .paused: return "Paused"
        case .overtime: return focus.engine.phase == .focus ? "Time's up" : "Break's over"
        case .running:
            let (word, date) = focus.engine.endsAt.map { ("Until", $0) } ?? ("Since", focus.engine.startedAt ?? now)
            return "\(word) \(date.formatted(date: .omitted, time: .shortened))"
        }
    }

    // MARK: Drawing

    private func draw(_ context: GraphicsContext, _ canvas: CGSize, minutes: Double) {
        let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        let line = size * 0.045
        let radius = canvas.width / 2 - line * 0.9

        // Minute marks inside the ring, longer every five.
        for minute in 0..<60 {
            let long = minute % 5 == 0
            let angle = Angle.degrees(Double(minute) * 6 - 90).radians
            let outer = radius - line * 1.15, inner = outer - (long ? size * 0.035 : size * 0.018)
            var mark = Path()
            mark.move(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
            mark.addLine(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
            context.stroke(mark, with: .style(.primary.opacity(long ? 0.35 : 0.16)), style: StrokeStyle(lineWidth: long ? 1.5 : 1, lineCap: .round))
        }

        func arc(to fraction: Double) -> Path {
            Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * fraction), clockwise: false) }
        }
        let stroke = StrokeStyle(lineWidth: line, lineCap: .round)
        context.stroke(arc(to: 1), with: .style(.primary.opacity(0.08)), style: stroke)
        guard minutes > 0 else { return }
        let hours = Int((minutes - 0.001) / 60)
        let rest = minutes / 60 - Double(hours)
        if hours > 0 { context.stroke(arc(to: 1), with: .color(tint.opacity(0.35)), style: stroke) }
        let dimmed = focus.engine.status == .paused
        context.stroke(arc(to: rest), with: .color(tint.opacity(dimmed ? 0.45 : 1)), style: stroke)

        if canDrag, isHovering || dragged != nil || focus.engine.status == .idle {
            let angle = Angle.degrees(360 * rest - 90).radians
            let grip = line * (dragged == nil ? 0.62 : 0.72)
            let place = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            context.fill(Path(ellipseIn: CGRect(x: place.x - grip, y: place.y - grip, width: grip * 2, height: grip * 2)), with: .color(.white))
            context.stroke(Path(ellipseIn: CGRect(x: place.x - grip, y: place.y - grip, width: grip * 2, height: grip * 2)), with: .color(tint), lineWidth: 1.5)
        }
    }

    private func write(_ context: GraphicsContext, _ canvas: CGSize, _ clock: String, _ caption: String) {
        let digits = context.resolve(Text(clock).font(.system(size: size * 0.215, weight: .light)).monospacedDigit().foregroundStyle(.primary))
        let note = context.resolve(Text(caption).font(.system(size: max(11, size * 0.058))).foregroundStyle(.secondary))
        let tall = digits.measure(in: canvas), low = note.measure(in: canvas), gap = size * 0.01
        let middle = canvas.width / 2, top = (canvas.height - tall.height - gap - low.height) / 2
        context.draw(note, at: CGPoint(x: middle, y: top + tall.height + gap + low.height / 2))
        // Times over an hour shrink to stay inside the marks.
        var fitted = context
        let scale = min(1, size * 0.66 / tall.width)
        fitted.translateBy(x: middle, y: top + tall.height / 2)
        fitted.scaleBy(x: scale, y: scale)
        fitted.draw(digits, at: .zero)
    }

    // MARK: Dragging

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let middle = size / 2
                let (dx, dy) = (value.location.x - middle, value.location.y - middle)
                // Only the ring is a handle; the middle is for reading.
                guard lastAngle != nil || hypot(value.startLocation.x - middle, value.startLocation.y - middle) > size * 0.36 else { return }
                let angle = (atan2(dy, dx) * 180 / .pi + 450).truncatingRemainder(dividingBy: 360)
                let before = dragged ?? focus.engine.remaining(at: .now) / 60
                let change = lastAngle.map { last in
                    var step = angle - last
                    if step > 180 { step -= 360 }      // crossed the top backwards
                    if step < -180 { step += 360 }     // crossed the top forwards
                    return step / 6
                } ?? (angle / 6 - before.truncatingRemainder(dividingBy: 60))   // a first press jumps to the pointer
                lastAngle = angle
                exact = min(180, max(1, (lastAngleWasSet ? exact : before) + change))
                lastAngleWasSet = true
                let snapped = exact.rounded()
                if snapped != dragged, dragged != nil, Int(snapped) % 5 == 0 { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                dragged = snapped
            }
            .onEnded { _ in
                if let dragged { focus.setRemaining(dragged * 60) }
                (dragged, lastAngle, lastAngleWasSet) = (nil, nil, false)
            }
    }

    @State private var exact = 0.0
    @State private var lastAngleWasSet = false
}
