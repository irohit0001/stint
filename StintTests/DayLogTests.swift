import Foundation
import Testing

@MainActor struct DayLogTests {
    private let categories = Category.starters
    private let morning = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ phase: Phase = .focus, _ category: Int? = nil, at minute: Double, for minutes: Double) -> Session {
        Session(phase: phase, categoryID: category.map { categories[$0].id }, start: morning + minute * 60, end: morning + (minute + minutes) * 60, active: minutes * 60, planned: 1500, completed: true, updated: morning, device: "test")
    }

    @Test func splitsTheDayByCategory() {
        let log = DayLog([session(.focus, 1, at: 90, for: 50), session(.focus, 0, at: 0, for: 25), session(.shortBreak, at: 25, for: 5), session(at: 200, for: 10), session(.focus, 1, at: 30, for: 25), session(.longBreak, at: 140, for: 45)], categories: categories)
        #expect(log.focus.map(\.kind) == [.focus(categories[0].id), .focus(categories[1].id), .focus(nil)])
        #expect(log.focus.map { $0.seconds / 60 } == [25.0, 75, 10])
        #expect(log.focus[1].sessions.map { $0.start.timeIntervalSince(morning) / 60 } == [30.0, 90])
        #expect(log.breaks?.seconds == 50 * 60 && log.breaks?.sessions.count == 2)
        #expect(log.total == 110 * 60 && log.count == 4)      // breaks are no focus time
        let starts = log.sessions.map { $0.start.timeIntervalSince(morning) / 60 }
        #expect(starts == [0.0, 25, 30, 90, 140, 200])
    }

    @Test func timeOfARemovedCategoryStays() {
        let log = DayLog([session(.focus, 2, at: 0, for: 25), session(at: 30, for: 5)], categories: Array(categories.prefix(2)))
        #expect(log.focus.map(\.kind) == [.focus(nil)])
        #expect(log.total == 30 * 60)
    }

    @Test func anEmptyDayAndADeletedSession() {
        #expect(DayLog([], categories: categories).focus.isEmpty)
        var gone = session(.focus, 0, at: 0, for: 25)
        gone.deleted = true
        let log = DayLog([gone], categories: categories)
        #expect(log.total == 0 && log.sessions.isEmpty && log.breaks == nil)
    }
}
