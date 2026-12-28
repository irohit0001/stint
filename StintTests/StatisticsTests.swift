import Foundation
import Testing

struct StatisticsTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.firstWeekday = 2
        return calendar
    }()

    func at(_ day: Int, _ hour: Int = 9, _ minute: Int = 0, month: Int = 6) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func focus(_ start: Date, _ minutes: Double = 25, category: UUID? = nil) -> Session {
        Session(phase: .focus, categoryID: category, start: start, end: start + minutes * 60, active: minutes * 60, planned: 1500, completed: true, updated: start, device: "a")
    }

    @Test func aWeekAddsUp() {
        let a = UUID(), b = UUID()
        // 2026-06-15 is a Monday
        let all = [focus(at(15), 50, category: a), focus(at(15, 14), 25, category: b), focus(at(17), 25, category: a), focus(at(22), 25), focus(at(10), 60)]
        let week = Statistics(span: .week, containing: at(16), sessions: all, now: at(30), calendar: calendar)
        #expect(week.total == 100 * 60)
        #expect(week.sessions == 3)
        #expect(week.activeDays == 2)
        #expect(week.averagePerActiveDay == 50 * 60)
        #expect(week.shares.map(\.categoryID) == [a, b])
        #expect(week.buckets.reduce(0) { $0 + $1.seconds } == week.total)
        #expect(week.previousTotal == 60 * 60)
        #expect(abs(week.trend! - 2.0 / 3) < 0.0001)
    }

    @Test func aWeekInProgressIsComparedWithTheSameDaysBefore() {
        // Now is Tuesday noon. Last week had an hour on Monday and three on Friday.
        let all = [focus(at(15), 60), focus(at(8), 60), focus(at(12), 180)]
        let week = Statistics(span: .week, containing: at(16, 12), sessions: all, now: at(16, 12), calendar: calendar)
        #expect(week.previousTotal == 3600)
        #expect(week.trend == 0)
    }

    @Test func nothingBeforeMeansNoTrend() {
        #expect(Statistics(span: .day, containing: at(15), sessions: [focus(at(15))], now: at(20), calendar: calendar).trend == nil)
        let empty = Statistics(span: .year, containing: at(15), sessions: [], now: at(20), calendar: calendar)
        #expect(empty.total == 0 && empty.averagePerActiveDay == 0 && empty.bestHour == nil && empty.buckets.isEmpty)
    }

    @Test func hoursSplitWhereTheClockTurns() {
        let day = Statistics(span: .day, containing: at(15), sessions: [focus(at(15, 10, 50), 25)], now: at(20), calendar: calendar)
        #expect(day.hours[10] == 600 && day.hours[11] == 900)
        #expect(day.bestHour == 11)
        #expect(day.buckets.map(\.seconds) == [600, 900])
    }

    @Test func pausesAreLeftOutOfTheHours() {
        // 9:40 to 12:20 with a pause from 10:00 to 12:10: thirty minutes, none of them at eleven.
        var session = focus(at(3, 9, 40), 30)
        session.end = at(3, 12, 20)
        session.pauses = [Pause(start: at(3, 10), end: at(3, 12, 10))]
        #expect(session.stretches() == [DateInterval(start: at(3, 9, 40), end: at(3, 10)), DateInterval(start: at(3, 12, 10), end: at(3, 12, 20))])
        let day = Statistics(span: .day, containing: at(3), sessions: [session], now: at(20), calendar: calendar)
        #expect(day.hours[9] == 20 * 60)
        #expect(day.hours[10] == 0)
        #expect(day.hours[11] == 0)
        #expect(day.hours[12] == 10 * 60)

        // Short pauses can be left in. After an edit, pauses may overlap, stick out or cover everything.
        #expect(session.stretches(withoutPausesOf: 3 * 3600) == [DateInterval(start: session.start, end: session.end)])
        session.pauses = [Pause(start: at(3, 9, 50), end: at(3, 10, 30)), Pause(start: at(3, 10), end: at(3, 10, 20)), Pause(start: at(3, 8), end: at(3, 9)), Pause(start: at(3, 12), end: at(3, 14)), Pause(start: at(3, 15))]
        #expect(session.stretches() == [DateInterval(start: at(3, 9, 40), end: at(3, 9, 50)), DateInterval(start: at(3, 10, 30), end: at(3, 12))])
        session.pauses = [Pause(start: at(3, 9), end: at(3, 13))]
        #expect(session.stretches() == [DateInterval(start: session.start, end: session.end)])
    }

    @Test func workPastMidnightStaysWithItsDay() {
        let day = Statistics(span: .day, containing: at(15), sessions: [focus(at(15, 23, 30), 60)], now: at(20), calendar: calendar)
        #expect(day.total == 3600)
        #expect(day.buckets.reduce(0) { $0 + $1.seconds } == 3600)
        #expect(day.buckets.allSatisfy { $0.date < day.interval.end })
        #expect(day.hours[0] == 1800 && day.hours[23] == 1800)
    }

    @Test func clockChangesDoNotLoseTime() {
        // US clocks went forward on 2026-03-08 and back on 2026-11-01.
        for date in [at(8, 1, 30, month: 3), at(1, 0, 30, month: 11)] {
            let day = Statistics(span: .day, containing: date, sessions: [focus(date, 120)], now: at(20), calendar: calendar)
            #expect(abs(day.hours.reduce(0, +) - 7200) < 0.001)
        }
        let streak = Streak(days: [at(7, month: 3), at(8, month: 3), at(9, month: 3)], today: at(9, month: 3), calendar: calendar)
        #expect(streak.current == 3)
    }

    @Test func aYearHasOneBarPerMonth() {
        let all = [focus(at(1, month: 1)), focus(at(28, month: 1)), focus(at(3, month: 12))]
        let year = Statistics(span: .year, containing: at(1), sessions: all, now: at(1), calendar: calendar)
        #expect(year.buckets.count == 2)
        #expect(year.buckets[0].seconds == 50 * 60)
    }

    @Test func streaks() {
        let days = [at(1), at(2), at(3), at(10), at(11)]
        #expect(Streak(days: days, today: at(11), calendar: calendar) == { var s = Streak(days: [], today: at(1), calendar: calendar); s.current = 2; s.best = 3; return s }())
        #expect(Streak(days: days, today: at(12), calendar: calendar).current == 2)   // today is not over yet
        #expect(Streak(days: days, today: at(13), calendar: calendar).current == 0)
        #expect(Streak(days: [at(5), at(5, 20)], today: at(5), calendar: calendar).best == 1)
    }

    @Test func widgetsDoNotShowYesterdayAsToday() {
        var snapshot = Snapshot()
        snapshot.day = calendar.startOfDay(for: at(15))
        snapshot.todaySeconds = 3000
        snapshot.todaySessions = 2
        snapshot.week = (9...15).map { .init(date: calendar.startOfDay(for: at($0)), seconds: Double($0)) }
        #expect(snapshot.current(at: at(15, 23), calendar: calendar) == snapshot)
        let next = snapshot.current(at: at(16), calendar: calendar)
        #expect(next.todaySeconds == 0 && next.todaySessions == 0)
        #expect(next.week.map(\.seconds) == [10, 11, 12, 13, 14, 15, 0])
    }

    @Test func widgetsReadWhatTheAppWrote() throws {
        let folder = URL.temporaryDirectory.appending(path: "stint-widgets-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Widgets/snapshot.json")
        #expect(Snapshot.read(from: file) == nil)
        var snapshot = Snapshot()
        snapshot.title = "Report"
        snapshot.todaySeconds = 3000
        try snapshot.write(to: file)
        #expect(Snapshot.read(from: file) == snapshot)
        // The only folder their sandbox lets them read. It's named in StintWidgets.entitlements.
        #expect(Snapshot.fileURL.path(percentEncoded: false).hasSuffix("/Library/Application Support/Stint/Widgets/snapshot.json"))
    }
}

struct RulesAndFormatTests {
    @Test func rulesAreCleanedUp() {
        #expect(SiteRules.normalise(" https://www.YouTube.com/ ") == "youtube.com")
        #expect(SiteRules.normalise("*.example.org") == "example.org")
        #expect(SiteRules.normalise("reddit.com/r/all/") == "reddit.com/r/all")
        #expect(SiteRules.normalise("https://www.youtube.com/?app=desktop") == "youtube.com")
        #expect(SiteRules.normalise("https://www.youtube.com/watch?v=abc#t=5") == "youtube.com/watch")
        #expect(SiteRules.normalise("example.com:8080/a") == "example.com/a")
        #expect(SiteRules.normalise("München.de") == "münchen.de")
        for junk in ["", "   ", "hello", "two words.com", ".com", "https://", "me@example.com", "?x=example.com"] { #expect(SiteRules.normalise(junk) == nil, "\(junk)") }
    }

    @Test func blockListCoversTheSiteAndNothingElse() {
        let rules = SiteRules(mode: .block, rules: ["youtube.com", "reddit.com/r/all"])
        for address in ["https://youtube.com", "https://www.youtube.com/watch?v=1", "http://m.youtube.com/", "https://www.reddit.com/r/all", "https://old.reddit.com/r/all/top", "HTTPS://YOUTUBE.COM/"] {
            #expect(rules.blocks(address), "\(address)")
        }
        for address in ["https://notyoutube.com", "https://youtube.com.evil.org", "https://example.com/?u=youtube.com", "https://reddit.com/r/swift", "https://reddit.com/r/allthings", "chrome://settings", "about:blank", "", "file:///Users/a/youtube.com", "not a url"] {
            #expect(!rules.blocks(address), "\(address)")
        }
    }

    @Test func allowListBlocksTheRest() {
        let pasted = SiteRules(mode: .block, rules: ["https://www.youtube.com/watch?v=abc", "example.com:8080", "münchen.de/Straße"])
        #expect(pasted.blocks("https://www.youtube.com/watch?v=other"))
        #expect(!pasted.blocks("https://www.youtube.com/"))
        #expect(pasted.blocks("https://example.com/x"))
        #expect(pasted.blocks("https://www.xn--mnchen-3ya.de/stra%C3%9Fe/7"))
        #expect(!pasted.blocks("https://xn--mnchen-3ya.de/"))

        let rules = SiteRules(mode: .allow, rules: ["github.com"])
        #expect(!rules.blocks("https://gist.github.com/x"))
        #expect(rules.blocks("https://news.ycombinator.com"))
        for address in ["http://localhost:3000", "about:blank", "favorites://", "file:///tmp/a.html"] { #expect(!rules.blocks(address), "\(address)") }
    }

    @Test func clocksReadRight() {
        #expect(DurationFormat.clock(1500) == "25:00")
        #expect(DurationFormat.clock(1499.4) == "25:00")
        #expect(DurationFormat.clock(0.2) == "0:01")
        #expect(DurationFormat.clock(0) == "0:00")
        #expect(DurationFormat.clock(5400) == "1:30:00")
        #expect(DurationFormat.over(42.9) == "+0:42")
        #expect(DurationFormat.short(5400) == "1h 30m")
        #expect(DurationFormat.short(7200) == "2h")
        #expect(DurationFormat.short(40) == "40s")
        #expect(DurationFormat.short(3599) == "1h")
        #expect(DurationFormat.short(0) == "0m")
    }

    @Test func settingsFromAnOlderVersionStillOpen() throws {
        let old = Data(#"{"dailyGoalMinutes":90,"menuBarStyle":"icon","autoStartBreaks":true,"autoStartFocus":true,"focusEndSound":"Glass"}"#.utf8)
        let prefs = Preferences.decode(old)
        #expect(prefs.dailyGoalMinutes == 90)
        #expect(prefs.menuBarStyle == .icon)
        #expect(!prefs.startsBreaks && !prefs.startsFocus)      // the first version switched by itself
        #expect(prefs.focusRing == "Radial")
        #expect(prefs.presets == Preset.builtIn)
        #expect(Preferences.decode(Data("junk".utf8)) == Preferences())
        #expect(Preferences.decode(try JSONEncoder().encode(prefs)) == prefs)
    }

    @Test func oneUnreadableSettingLeavesTheOthersAlone() {
        let damaged = Data(#"{"dailyGoalMinutes":45,"menuBarStyle":"hologram","blockedSites":["videos.example"],"soundVolume":"loud","commitment":true}"#.utf8)
        let prefs = Preferences.decode(damaged)
        #expect(prefs.dailyGoalMinutes == 45)
        #expect(prefs.blockedSites == ["videos.example"])
        #expect(prefs.commitment)
        #expect(prefs.menuBarStyle == Preferences().menuBarStyle)
        #expect(prefs.soundVolume == Preferences().soundVolume)
    }
}
