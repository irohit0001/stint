import SwiftUI

/// What a click on the running timer shows: just the time, pause and stop, like the Clock app's timer. A click on the time shows the rest.
struct TimerCard: View {
    let focus: FocusController
    let tint: Color
    let showAll: () -> Void
    let close: () -> Void

    var body: some View {
        let engine = focus.engine, isPaused = engine.status == .paused
        HStack(spacing: 7) {
            round(isPaused ? "play.fill" : "pause.fill", isPaused ? "Resume" : "Pause", color: tint, fill: tint.opacity(0.3)) { isPaused ? focus.resume() : focus.pause() }
                .checked("pause")
            round("xmark", "Stop and save", color: .white, fill: .white.opacity(0.22)) { close(); focus.stop() }
                .checked("stop")
            Button(action: showAll) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Spacer(minLength: 0)
                    Text(isPaused ? "Paused" : engine.phase.isBreak ? "Break" : "Focus").font(.system(size: 14, weight: .medium)).lineLimit(1).fixedSize()
                    Ticking(engine: engine) { date in
                        let time = engine.clock(at: date)
                        Text(time).font(.system(size: time.count > 5 ? 26 : 33, weight: .light)).monospacedDigit().lineLimit(1).fixedSize()
                    }
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.5)).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 6 }
                }
                .foregroundStyle(tint).opacity(isPaused ? 0.75 : 1)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .checked("time")
            .help("Show everything")
            .accessibilityHint("Shows the whole timer")
        }
        .frame(height: 38)
        .padding(.leading, 9).padding(.trailing, 14).padding(.vertical, 8)
        .frame(width: PanelView.width)
        .environment(\.colorScheme, .dark)
    }

    private func round(_ symbol: String, _ name: String, color: Color, fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: once(action)) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(color).contentTransition(.symbolEffect(.replace))
                .frame(width: 36, height: 36).background(fill, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!focus.canInterrupt).opacity(focus.canInterrupt ? 1 : 0.4)
        .help(focus.canInterrupt ? name : "Commitment mode is on until time is up").accessibilityLabel(name)
    }
}
