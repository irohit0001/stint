import Foundation
import Testing

/// Time that is counted until the user stops it, for whoever doesn't know beforehand how long it will take.
@MainActor struct StopwatchTests {
    /// Everything a stopwatch must never do.
    private func disturbances(_ rig: Rig) -> [FocusController.Event] {
        rig.events.filter {
            switch $0 {
            case .reachedEnd, .overtime, .nearlyDone, .paused(automatic: true), .wentAway: true
            default: false
            }
        }
    }

    @Test func aBreakCountsUntilTheUserIsBack() {
        let rig = Rig { $0.warnsBeforeEnd = true; $0.awayMinutes = 5 }
        rig.focus.start(.shortBreak, stopwatch: true)
        let begin = rig.date
        rig.leave()
        rig.pass(minutes: 95)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.focus.engine.elapsed(at: rig.date) == 95 * 60)
        #expect(disturbances(rig).isEmpty)
        rig.focus.toggle()
        #expect(rig.focus.engine.status == .idle)
        #expect(rig.focus.engine.phase == .focus)
        #expect(!rig.focus.engine.isStopwatch)
        let log = rig.allSessions
        #expect(log.count == 1)
        #expect(log[0].phase == .shortBreak && log[0].phaseName == "Break" && log[0].isStopwatch)
        #expect(log[0].start == begin && log[0].active == 95 * 60 && log[0].completed)
    }

    @Test func aBreakCountsThroughSleepAndLock() {
        let rig = Rig()
        rig.focus.start(.shortBreak, stopwatch: true)
        rig.pass(minutes: 3)
        rig.sleep(minutes: 40)
        rig.lock(minutes: 17)
        #expect(disturbances(rig).isEmpty)
        rig.focus.stop()
        #expect(rig.allSessions.map(\.active) == [60 * 60])
    }

    @Test func focusCountsUpAndPauses() {
        let rig = Rig()
        rig.focus.useStopwatch(true)
        #expect(rig.focus.engine.isStopwatch && rig.focus.engine.status == .idle)
        rig.focus.title = "Read"
        rig.focus.start()
        rig.pass(minutes: 200)
        rig.focus.toggle()
        #expect(rig.focus.engine.status == .paused)
        rig.pass(minutes: 30)
        #expect(rig.focus.engine.elapsed(at: rig.date) == 200 * 60)
        rig.focus.toggle()
        rig.pass(minutes: 10)
        #expect(rig.focus.engine.elapsed(at: rig.date) == 210 * 60)
        #expect(rig.focus.engine.beat == rig.date - 210 * 60)
        rig.focus.stop()
        #expect(rig.focusSessions.map(\.active) == [210 * 60])
        #expect(rig.focusSessions[0].title == "Read" && rig.focusSessions[0].pauses.count == 1)
        #expect(disturbances(rig).isEmpty)
        #expect(rig.focus.engine.phase == .shortBreak)      // longer than a usual session, so its break is next
        #expect(!rig.focus.engine.isStopwatch)
    }

    @Test func aShortOneIsNoFullSession() {
        let rig = Rig()
        rig.focus.start(.focus, stopwatch: true)
        rig.pass(minutes: 10)
        rig.focus.stop()
        #expect(rig.focus.engine.phase == .focus && rig.focus.engine.finishedInCycle == 0)
        #expect(rig.focusSessions.map(\.completed) == [true])      // nothing was cut short
        rig.focus.start(.focus, stopwatch: true)
        rig.pass(minutes: 10)
        rig.focus.skip()
        #expect(rig.focus.engine.phase == .shortBreak && rig.focus.engine.finishedInCycle == 1)
        #expect(rig.focus.engine.status == .running && !rig.focus.engine.isStopwatch)
    }

    @Test func aFocusTimerCanLoseItsEnd() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 20)
        rig.focus.useStopwatch(true)
        rig.pass(minutes: 40)
        #expect(disturbances(rig).isEmpty)
        #expect(rig.focus.engine.elapsed(at: rig.date) == 60 * 60)
        rig.focus.useStopwatch(false)      // and doesn't get it back
        #expect(rig.focus.engine.isStopwatch)
        rig.focus.stop()
        #expect(rig.focusSessions.map(\.active) == [60 * 60])
    }

    @Test(arguments: [true, false]) func soCanOneThatRanOver(counts: Bool) {
        let rig = Rig { $0.countsOvertime = counts }
        rig.focus.start(.shortBreak)
        rig.pass(minutes: 8)
        #expect(rig.focus.engine.status == .overtime)
        rig.focus.useStopwatch(true)
        #expect(rig.focus.engine.status == .running)
        let before = rig.events.count
        rig.pass(minutes: 60)
        #expect(rig.events.count == before)
        rig.focus.stop()
        #expect(rig.allSessions.map(\.active) == [(counts ? 68 : 65) * 60])
    }

    @Test func aPausedTimerCanLoseItsEndToo() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 10)
        rig.focus.pause()
        rig.pass(minutes: 5)
        rig.focus.useStopwatch(true)
        #expect(rig.focus.engine.status == .paused && rig.focus.engine.elapsed(at: rig.date) == 10 * 60)
        rig.focus.resume()
        rig.pass(minutes: 30)
        #expect(rig.focus.engine.elapsed(at: rig.date) == 40 * 60)
    }

    @Test func thereIsNoEndToMove() {
        let rig = Rig()
        rig.focus.start(.shortBreak, stopwatch: true)
        rig.pass(minutes: 2)
        rig.focus.extend(minutes: 5)
        rig.focus.setRemaining(60)
        #expect(rig.focus.engine.isStopwatch && rig.focus.engine.endsAt == nil)
        rig.pass(minutes: 10)
        #expect(rig.focus.engine.status == .running)
    }

    @Test func breaksCanAlwaysUseIt() {
        let rig = Rig { $0.countsBreaksUp = true }
        #expect(!rig.focus.engine.isStopwatch)
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.skip()
        #expect(rig.focus.engine.phase == .shortBreak && rig.focus.engine.isStopwatch && rig.focus.engine.status == .running)
        rig.pass(minutes: 33)
        rig.focus.skip()      // straight on to focus, which has its usual length
        #expect(rig.focus.engine.phase == .focus && !rig.focus.engine.isStopwatch)
        #expect(rig.minutesLeft == 25)
        #expect(rig.allSessions.map(\.active) == [33 * 60, 25 * 60])
        // Someone who gives a length gets it.
        rig.focus.start(.shortBreak, minutes: 7)
        #expect(!rig.focus.engine.isStopwatch && rig.minutesLeft == 7)
    }

    @Test func theChoiceIsForOnePhase() {
        let rig = Rig()
        rig.focus.prepare(.shortBreak)
        rig.focus.useStopwatch(true)
        rig.focus.prepare(.focus)
        #expect(rig.focus.engine.isStopwatch)
        rig.focus.useStopwatch(false)
        #expect(rig.minutesLeft == 25)
        rig.settings.prefs.countsBreaksUp = true
        rig.focus.prepare(.shortBreak)
        #expect(rig.focus.engine.isStopwatch)
        rig.focus.prepare(.focus)
        #expect(!rig.focus.engine.isStopwatch)
        rig.focus.prepare(.shortBreak)
        rig.settings.prefs.countsBreaksUp = false
        #expect(!rig.focus.engine.isStopwatch && rig.minutesLeft == 5)
        rig.focus.useStopwatch(true)
        rig.settings.prefs.presetID = Preset.deep.id
        #expect(rig.focus.engine.isStopwatch)
    }

    @Test func aLinedUpOneLapsesLikeAnyBreak() {
        let rig = Rig { $0.countsBreaksUp = true }
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.stop()
        #expect(rig.focus.engine.phase == .shortBreak && rig.focus.engine.isStopwatch)
        rig.pass(minutes: 5)
        #expect(rig.focus.engine.phase == .focus && !rig.focus.engine.isStopwatch)
    }

    @Test func aLongOneIsALongBreak() {
        let rig = Rig()
        for minutes in [14.0, 15] {
            rig.focus.start()
            rig.pass(minutes: 25)
            rig.focus.start(.shortBreak, stopwatch: true)
            let done = rig.focus.engine.finishedInCycle
            rig.pass(minutes: minutes)
            rig.focus.stop()
            #expect(rig.focus.engine.finishedInCycle == (minutes < 15 ? done : 0))
        }
    }

    @Test func commitmentCannotHoldWhatNeverEnds() {
        let rig = Rig { $0.commitment = true }
        rig.focus.start(.focus, stopwatch: true)
        rig.pass(minutes: 5)
        #expect(rig.focus.canInterrupt)
        rig.focus.stop()
        #expect(rig.focus.engine.status == .idle)
        rig.focus.start(.focus)
        rig.focus.useStopwatch(true)      // which would be a way out
        #expect(!rig.focus.engine.isStopwatch && !rig.focus.canInterrupt)
    }

    @Test func leavingPausesFocusAsUsual() {
        let rig = Rig { $0.awayMinutes = 10 }
        rig.focus.start(.focus, stopwatch: true)
        rig.pass(minutes: 30)
        rig.leave()
        rig.pass(minutes: 60)
        #expect(rig.focus.engine.status == .paused)
        rig.comeBack()
        rig.focus.countTimeAway()
        #expect(rig.focus.engine.elapsed(at: rig.date) == 90 * 60)
        rig.lock(minutes: 20)
        #expect(rig.focus.engine.status == .paused)
        rig.focus.resume()
        rig.pass(minutes: 5)
        #expect(rig.focus.engine.elapsed(at: rig.date) == 95 * 60)
    }

    @Test func itOutlivesACrash() {
        let rig = Rig()
        rig.focus.start(.shortBreak, stopwatch: true)
        rig.pass(minutes: 12)
        rig.launch()
        #expect(rig.focus.engine.isStopwatch && rig.focus.engine.status == .running)
        #expect(rig.focus.engine.elapsed(at: rig.date) == 12 * 60)
        // The Mac goes down for the night: what is known to have passed is kept.
        rig.pass(minutes: 1)
        rig.date += 600 * 60
        rig.boot = rig.date - 30
        rig.launch()
        #expect(rig.focus.engine.status == .idle)
        #expect(rig.allSessions.count == 1)
        #expect((8 * 60)...(13 * 60) ~= rig.allSessions[0].active)
    }

    @Test func aTimerSavedBeforeThereWasOneStillOpens() throws {
        let rig = Rig()
        rig.focus.start()
        let saved = try #require(rig.defaults.data(forKey: "timer"))
        let engine = try #require((try JSONSerialization.jsonObject(with: saved) as? [String: Any])?["engine"] as? [String: Any])
        // The stopwatch is a planned length of 0, so what is saved has the same fields as ever.
        #expect(Set(engine.keys) == ["phase", "status", "planned", "startedAt", "endsAt", "pauses", "finishedInCycle"])
    }

    @Test func theClockShowsWholeSeconds() {
        var engine = TimerEngine(planned: TimerEngine.noEnd)
        let begin = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(engine.beat == nil && engine.clock(at: begin) == "0:00")
        engine.start(at: begin)
        #expect(engine.clock(at: begin + 0.99) == "0:00" && engine.clock(at: begin + 59.5) == "0:59" && engine.clock(at: begin + 3725) == "1:02:05")
        engine.pause(at: begin + 100)
        engine.resume(at: begin + 130.5)
        #expect(engine.beat == begin + 30.5 && engine.clock(at: begin + 131) == "1:40")
    }
}
