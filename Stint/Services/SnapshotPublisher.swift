import Foundation
import WidgetKit

/// Tells the widgets when something changed. Between changes they count down by themselves.
final class SnapshotPublisher {
    private let focus: FocusController
    private let history: HistoryStore
    private let settings: SettingsStore
    private var last: Snapshot?
    private var pending = false

    init(focus: FocusController, history: HistoryStore, settings: SettingsStore) {
        self.focus = focus
        self.history = history
        self.settings = settings
        focus.observe { [weak self] _ in self?.schedule() }
        settings.onChange { [weak self] old, new in if old.dailyGoalMinutes != new.dailyGoalMinutes { self?.schedule() } }
        // Sessions also change in the History window and through sync.
        Task { [weak self] in for await _ in Observations({ history.revision }) { self?.schedule() } }
    }

    /// Several events often arrive together, such as "finished" and "started". One update covers them.
    func schedule() {
        guard !pending else { return }
        pending = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            self?.publish()
        }
    }

    private func publish() {
        pending = false
        let now = Date.now, calendar = Calendar.current, engine = focus.engine
        let totals = history.dailyTotals(calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let snapshot = Snapshot(
            phase: engine.phase, status: engine.status, title: focus.title, color: history.category(focus.categoryID)?.color,
            planned: engine.planned, remaining: engine.isOpenEnded ? engine.elapsed(at: now).rounded(.down) : engine.remaining(at: now), endsAt: engine.endsAt, since: engine.isOpenEnded ? engine.beat : nil, day: today,
            todaySeconds: totals[today] ?? 0, todaySessions: history.sessions(from: today).count,
            goalSeconds: TimeInterval(settings.prefs.dailyGoalMinutes * 60),
            streak: Streak(days: totals.keys, today: now, calendar: calendar).current,
            week: (0..<7).reversed().compactMap { back in
                calendar.date(byAdding: .day, value: -back, to: today).map { Snapshot.Day(date: $0, seconds: totals[$0] ?? 0) }
            })
        // A running timer's time left always differs, but the widgets go by its end date.
        var comparable = snapshot
        if engine.status == .running || engine.status == .overtime { comparable.remaining = 0 }
        guard comparable != last else { return }
        last = comparable
        try? snapshot.write()
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}
