import Foundation
import Testing

@MainActor struct FocusControllerTests {
    @Test func nothingSwitchesOrEndsByItself() {
        let rig = Rig()
        rig.focus.title = "Write report"
        rig.focus.start()
        rig.pass(minutes: 25)
        #expect(rig.events.last == .reachedEnd(.focus))
        rig.pass(minutes: 600)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .overtime)
        #expect(rig.allSessions.isEmpty)
        rig.focus.toggle()
        #expect(rig.focusSessions.map(\.active) == [625 * 60])
        #expect(rig.focusSessions[0].planned == 25 * 60)
        #expect(rig.focusSessions[0].completed)

        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.status == .running)
        rig.pass(minutes: 12)
        #expect(rig.events.contains(.reachedEnd(.shortBreak)))
        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.status == .overtime)
        rig.focus.toggle()
        #expect(rig.allSessions[0].phase == .shortBreak)
        #expect(rig.allSessions[0].active == 12 * 60)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .running)
    }

    @Test func aWholeCycleRunsByItselfIfAskedTo() {
        let rig = Rig { $0.startsBreaks = true; $0.startsFocus = true }
        rig.focus.title = "Write report"
        rig.focus.start()
        // 4 x 25 focus, 3 x 5 short breaks, 1 x 15 long break = 130 minutes
        rig.pass(minutes: 129)
        #expect(rig.focus.engine.phase == .longBreak)
        rig.pass(minutes: 1)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.focus.engine.finishedInCycle == 0)
        #expect(rig.focusSessions.count == 4)
        #expect(rig.focusSessions.allSatisfy { $0.completed && $0.active == 1500 && $0.title == "Write report" })
        #expect(rig.allSessions.filter { $0.phase == .shortBreak }.count == 3)
        #expect(rig.allSessions.filter { $0.phase == .longBreak }.count == 1)
    }

    @Test func keepingGoingPutsOffTheNextReminder() {
        let rig = Rig()
        rig.focus.start()
        rig.focus.keepGoing()
        #expect(!rig.focus.keepsGoing)      // not before time is up
        rig.pass(minutes: 28)
        rig.focus.keepGoing()
        #expect(rig.focus.keepsGoing)
        #expect(rig.events.last == .keptGoing(.focus))
        rig.events = []
        rig.pass(minutes: 4)
        #expect(rig.events.isEmpty)
        rig.pass(minutes: 2)
        #expect(rig.events == [.overtime(.focus, minutes: 8)])
        rig.focus.skip()
        #expect(!rig.focus.keepsGoing)
        #expect(rig.focusSessions[0].active == 34 * 60)
    }

    @Test func pausedTimeIsNotFocusTime() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 10)
        rig.focus.pause()
        rig.pass(minutes: 7)
        #expect(rig.minutesLeft == 15)
        rig.focus.resume()
        rig.pass(minutes: 15)
        rig.focus.skip()
        let session = rig.focusSessions[0]
        #expect(session.active == 1500)
        #expect(session.end.timeIntervalSince(session.start) == 32 * 60)
        #expect(session.pauses.count == 1)
        #expect(session.completed)
    }

    @Test func aPausedTimerSchedulesNothing() {
        let rig = Rig()
        #expect(!rig.hasPendingWake)
        rig.focus.start()
        #expect(rig.hasPendingWake)
        rig.focus.pause()
        #expect(!rig.hasPendingWake)
    }

    @Test func theUserMovesOnToTheBreak() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 28)
        #expect(rig.focus.engine.status == .overtime)
        #expect(rig.events.contains(.reachedEnd(.focus)))
        #expect(rig.focusSessions.isEmpty)
        rig.focus.toggle()
        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.focusSessions[0].active == 28 * 60)
        #expect(rig.focusSessions[0].planned == 25 * 60)
    }

    @Test func overtimeCanBeLeftOut() {
        let rig = Rig { $0.countsOvertime = false }
        rig.focus.start()
        rig.pass(minutes: 40)
        rig.focus.skip()
        #expect(rig.focusSessions[0].active == 25 * 60)
        #expect(rig.focusSessions[0].end == rig.focusSessions[0].start + 25 * 60)
        rig.pass(minutes: 20)
        rig.focus.skip()
        #expect(rig.allSessions[0].phase == .shortBreak)
        #expect(rig.allSessions[0].active == 5 * 60)
    }

    @Test func overtimeStopsCountingForAnEmptyChairIfAskedTo() {
        for (minutes, counted) in [(0, 46), (5, 26)] {
            let rig = Rig { $0.awayMinutes = minutes }
            rig.focus.start()
            rig.pass(minutes: 26)
            rig.leave()
            rig.pass(minutes: 20)
            #expect(rig.focus.engine.overtime(at: rig.date) == TimeInterval(counted - 25) * 60)
            rig.comeBack()
            rig.focus.skip()
            #expect(rig.focusSessions[0].active == TimeInterval(counted) * 60)
            #expect(rig.focusSessions[0].end == rig.focusSessions[0].start + TimeInterval(counted) * 60)
            #expect(rig.focusSessions[0].pauses.isEmpty)
        }
    }

    @Test func workAfterAnAbsenceStillCounts() {
        let rig = Rig { $0.awayMinutes = 5 }
        rig.focus.start()
        rig.pass(minutes: 30)
        rig.leave()
        rig.pass(minutes: 10)
        rig.comeBack()
        rig.pass(minutes: 10)
        rig.focus.skip()
        // 25 + 5 before leaving + 10 after. Coming back is noticed within a minute.
        let session = rig.focusSessions[0]
        #expect((39 * 60...40 * 60).contains(session.active))
        #expect(session.end == rig.date)
        #expect(session.pauses.count == 1)
        #expect(session.end.timeIntervalSince(session.start) == session.active + session.pauses[0].duration)
    }

    @Test func lockingTheScreenInOvertimeOnlyCostsThatTime() {
        for timerFirst in [false, true] {
            let rig = Rig()
            rig.focus.start()
            rig.pass(minutes: 28)
            rig.sleep(minutes: 2, timerFirst: timerFirst)
            rig.pass(minutes: 40)
            rig.focus.skip()
            #expect(rig.focusSessions[0].active == 68 * 60, "timer first: \(timerFirst)")
        }
    }

    @Test func aLockedScreenPastTheEndWaitsAndDoesNotCount() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 27)
        rig.lock(minutes: 600)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .overtime)
        #expect(rig.focus.engine.overtime(at: rig.date) == 2 * 60)
        rig.pass(minutes: 5)
        rig.focus.stop()
        let session = rig.focusSessions[0]
        #expect(session.active == 32 * 60)
        #expect(session.pauses.map(\.duration) == [600 * 60])
        #expect(session.end == rig.date)

        // Stopped while still away, such as from another app: the work ended when the user left.
        let gone = Rig()
        gone.focus.start()
        gone.pass(minutes: 27)
        gone.focus.systemWillSleep()
        gone.pass(minutes: 30)
        gone.focus.stop()
        #expect(gone.focusSessions[0].active == 27 * 60)
        #expect(gone.focusSessions[0].end == gone.focusSessions[0].start + 27 * 60)
    }

    @Test func endingASessionRightAfterALongAbsenceEndsItWhenTheUserLeft() {
        // Time is up at five to six, the user goes home and presses Stop the next morning.
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 27)
        rig.lock(minutes: 900)
        rig.pass(minutes: 0.2)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 27 * 60)
        #expect(rig.focusSessions[0].end == rig.focusSessions[0].start + 27 * 60)
        #expect(rig.focusSessions[0].pauses.isEmpty)
        #expect(rig.focusSessions[0].completed)

        // The same in the middle of a session, even if they press Resume first.
        let early = Rig()
        early.focus.start()
        early.pass(minutes: 12)
        early.lock(minutes: 900)
        early.focus.resume()
        early.pass(minutes: 1)
        early.focus.stop()
        #expect(early.focusSessions[0].active == 12 * 60)
        #expect(early.focusSessions[0].end == early.focusSessions[0].start + 12 * 60)
        #expect(!early.focusSessions[0].completed)

        // But not if they came back to work: the last minute of a session is work, and so is anything after a short pause.
        let worked = Rig()
        worked.focus.start()
        worked.pass(minutes: 24)
        worked.lock(minutes: 45)
        worked.focus.resume()
        worked.pass(minutes: 1.5)
        worked.focus.stop()
        #expect(worked.focusSessions[0].active == 25.5 * 60)
        #expect(worked.focusSessions[0].end == worked.date)
        let short = Rig()
        short.focus.start()
        short.pass(minutes: 26)
        short.lock(minutes: 5)
        short.pass(minutes: 1)
        short.focus.stop()
        #expect(short.focusSessions[0].active == 27 * 60)
        #expect(short.focusSessions[0].end == short.date)

        // Nor if time past the end doesn't count anyway.
        let planned = Rig { $0.countsOvertime = false }
        planned.focus.start()
        planned.pass(minutes: 27)
        planned.lock(minutes: 60)
        planned.focus.stop()
        #expect(planned.focusSessions[0].active == 25 * 60)
        #expect(planned.focusSessions[0].end == planned.focusSessions[0].start + 25 * 60)
    }

    @Test func leavingPastTheEndIsToldOnce() {
        for counts in [true, false] {
            let rig = Rig { $0.countsOvertime = counts }
            rig.focus.start()
            rig.pass(minutes: 25)
            rig.focus.keepGoing()
            rig.pass(minutes: 1)
            rig.events = []
            // Locking first and sleeping later is one absence.
            rig.focus.systemWillSleep()
            #expect(rig.events == [.wentAway])
            #expect(rig.focus.isAway)
            #expect(!rig.focus.willRemind)
            rig.pass(minutes: 1)
            rig.focus.systemWillSleep()
            rig.pass(minutes: 30)
            #expect(rig.events == [.wentAway])
            rig.focus.systemDidWake()
            #expect(rig.events == [.wentAway, .cameBack])
            #expect(!rig.focus.isAway)
            #expect(rig.focus.willRemind)
        }
        // Breaks go on, whoever is there.
        let rig = Rig()
        rig.focus.start(.shortBreak)
        rig.pass(minutes: 6)
        rig.events = []
        rig.lock(minutes: 3)
        #expect(rig.events.isEmpty)
    }

    @Test func keepGoingBringsTheRemindersBack() {
        let rig = Rig()
        var reminders: Int { rig.events.filter { if case .overtime = $0 { true } else { false } }.count }
        rig.focus.start(.shortBreak)
        rig.leave()
        rig.pass(minutes: 5 + 17)
        #expect(reminders == 3)
        #expect(!rig.focus.willRemind)
        // Back for one click, and gone again.
        rig.comeBack()
        rig.focus.keepGoing()
        rig.leave()
        #expect(rig.focus.willRemind)
        rig.pass(minutes: 60)
        #expect(reminders == 6)
        #expect(!rig.focus.willRemind)
    }

    @Test func whoeverAnswersIsBack() {
        // Not typing for 15 minutes counts as away. The time stood still until the answer, and then it runs.
        let rig = Rig { $0.awayMinutes = 15 }
        rig.focus.start()
        rig.pass(minutes: 24)
        rig.leave()
        rig.pass(minutes: 26)
        #expect(rig.focus.isAway)
        rig.comeBack()
        rig.focus.keepGoing()
        #expect(!rig.focus.isAway)
        rig.pass(minutes: 14)
        #expect(rig.focus.engine.overtime(at: rig.date) == 14 * 60)

        // Turning the option off must not leave the clock standing.
        let off = Rig { $0.awayMinutes = 15 }
        off.focus.start()
        off.pass(minutes: 25)
        off.leave()
        off.pass(minutes: 20)
        #expect(off.focus.isAway)
        off.comeBack()
        off.settings.prefs.awayMinutes = 0
        off.pass(minutes: 60)
        #expect(off.focus.engine.overtime(at: off.date) == 60 * 60)
    }

    @Test func aLockedScreenStaysAwayWhateverTheLastKeyPress() {
        let rig = Rig { $0.awayMinutes = 30 }
        rig.focus.start()
        rig.pass(minutes: 41)
        rig.lock(minutes: 25)
        rig.pass(minutes: 3)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 44 * 60)
    }

    @Test func aCrashLosesFiveMinutesAtMost() {
        let rig = Rig { $0.overtimeReminder = 0 }
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.keepGoing()
        rig.pass(minutes: 182)
        rig.launch()
        #expect(rig.focus.engine.status == .overtime)
        #expect(rig.focus.engine.overtime(at: rig.date) == 180 * 60)
        #expect(!rig.events.contains { if case .overtime = $0 { true } else { false } })
    }

    @Test func timeAwayCountsIfTheUserSaysSo() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 10)
        rig.lock(minutes: 12)
        #expect(rig.focus.engine.status == .paused)
        #expect(rig.minutesLeft == 15)
        rig.focus.countTimeAway()
        #expect(rig.focus.engine.status == .running)
        #expect(rig.minutesLeft == 3)
        rig.pass(minutes: 5)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 27 * 60)
        #expect(rig.focusSessions[0].pauses.isEmpty)

        // Long enough for the end to have passed meanwhile. An earlier pause stays one.
        let late = Rig()
        late.focus.start()
        late.pass(minutes: 5)
        late.focus.pause()
        late.pass(minutes: 2)
        late.focus.resume()
        late.lock(minutes: 40)
        late.focus.countTimeAway()
        late.pass(minutes: 0)
        #expect(late.events.last == .reachedEnd(.focus))
        #expect(late.focus.engine.overtime(at: late.date) == 20 * 60)
        late.focus.stop()
        #expect(late.focusSessions[0].active == 45 * 60)
        #expect(late.focusSessions[0].pauses.map(\.duration) == [2 * 60])

        // Not something to say about a timer that runs, or that nobody started.
        late.focus.countTimeAway()
        #expect(late.focus.engine.status == .idle)
        late.focus.start(.focus)
        late.focus.countTimeAway()
        #expect(late.minutesLeft == 25)
    }

    @Test func focusBehindALockedScreenHasNoReminders() {
        let rig = Rig()
        func reminders() -> Int { rig.events.filter { if case .overtime = $0 { true } else { false } }.count }
        rig.focus.start()
        rig.pass(minutes: 26)
        rig.lock(minutes: 60)
        #expect(reminders() == 0)
        rig.pass(minutes: 6)
        #expect(reminders() == 1)
        rig.focus.skip()
        // A break is what a locked Mac is for, so that one does ring.
        rig.lock(minutes: 60)
        #expect(reminders() == 4)
    }

    @Test func theMacIsNeededUntilTheLastReminder() {
        let rig = Rig()
        rig.focus.start()
        #expect(!rig.focus.willRemind)
        rig.pass(minutes: 25)
        #expect(rig.focus.willRemind)
        rig.focus.skip()
        #expect(!rig.focus.willRemind)
        rig.leave()
        rig.pass(minutes: 5)
        for _ in 0..<3 {
            #expect(rig.focus.willRemind)
            rig.pass(minutes: 5)
        }
        #expect(!rig.focus.willRemind)
        let quiet = Rig { $0.overtimeReminder = 0 }
        quiet.focus.start()
        quiet.pass(minutes: 25)
        #expect(!quiet.focus.willRemind)
    }

    @Test func anEmptyChairIsNotRemindedAllNight() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.skip()
        rig.pass(minutes: 1)
        rig.leave()
        rig.pass(minutes: 600)
        func reminders() -> Int { rig.events.filter { if case .overtime(.shortBreak, _) = $0 { true } else { false } }.count }
        #expect(rig.focus.engine.status == .overtime)
        #expect(reminders() == 3)
        rig.comeBack()
        rig.pass(minutes: 5)
        #expect(reminders() == 4)
        // Nobody rests for ten hours: that was a break, and then the end of the day.
        rig.focus.skip()
        #expect(rig.allSessions.first { $0.phase == .shortBreak }?.active == TimeInterval(300))
        #expect(rig.focus.engine.finishedInCycle == 0)
    }

    @Test func withPausingOffTimeAsleepCounts() {
        for timerFirst in [false, true] {
            let rig = Rig { $0.pausesOnSleep = false }
            rig.focus.start()
            rig.pass(minutes: 10)
            rig.sleep(minutes: 30, timerFirst: timerFirst)
            #expect(rig.focus.engine.status == .overtime)
            rig.pass(minutes: 3)
            rig.sleep(minutes: 7, timerFirst: timerFirst)
            rig.focus.skip()
            #expect(rig.focusSessions[0].active == 50 * 60, "timer first: \(timerFirst)")
            #expect(rig.focusSessions[0].pauses.isEmpty)
        }
    }

    @Test func remindsWhenRunningOver() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 36)
        #expect(rig.events.contains(.overtime(.focus, minutes: 5)))
        #expect(rig.events.contains(.overtime(.focus, minutes: 10)))
        let quiet = Rig { $0.overtimeReminder = 0 }
        quiet.focus.start()
        quiet.pass(minutes: 60)
        #expect(!quiet.events.contains { if case .overtime = $0 { true } else { false } })
    }

    @Test func doesNotStartFocusForAnEmptyChair() {
        let rig = Rig { $0.startsBreaks = true; $0.startsFocus = true }
        rig.focus.start()
        rig.pass(minutes: 26)
        rig.leave()
        rig.pass(minutes: 10)
        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.status == .overtime)
        rig.comeBack()
        rig.focus.toggle()
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.allSessions.first { $0.phase == .shortBreak }?.active == TimeInterval(11 * 60))
    }

    @Test func doesNotStartFocusBehindALockedScreen() {
        let rig = Rig { $0.startsBreaks = true; $0.startsFocus = true }
        rig.focus.start()
        rig.pass(minutes: 29)
        rig.lock(minutes: 4)        // the break ends one minute in, too soon to look idle
        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.status == .overtime)
        #expect(rig.focusSessions.count == 1)
    }

    @Test func stoppingEarlyKeepsAPartialSession() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 12)
        rig.focus.stop()
        #expect(rig.focus.engine.status == .idle)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focusSessions[0].active == 12 * 60)
        #expect(!rig.focusSessions[0].completed)
        #expect(rig.focus.engine.finishedInCycle == 0)
        #expect(rig.events.last == .stopped)
    }

    @Test func stoppingAFullSessionLinesUpItsBreak() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 27)
        rig.focus.stop()
        #expect(rig.focus.engine.status == .idle)
        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.finishedInCycle == 1)
        #expect(rig.focusSessions[0].active == 27 * 60)
        #expect(rig.events.last == .stopped)

        // Nothing starts by itself. When the user does start it, it is a break like any other.
        rig.pass(minutes: 3)
        #expect(rig.focus.engine.status == .idle)
        rig.focus.start()
        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.minutesLeft == 5)
        rig.pass(minutes: 6)
        rig.focus.stop()
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.allSessions.count == 2)
    }

    @Test func aBreakNobodyStartsIsPassedOver() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.stop()
        rig.pass(minutes: 4.9)
        #expect(rig.focus.engine.phase == .shortBreak)
        rig.pass(minutes: 0.2)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .idle)
        #expect(rig.focus.engine.finishedInCycle == 1)
        #expect(rig.minutesLeft == 25)

        // The same for one picked from the menu, and the user can pass over it sooner.
        rig.focus.prepare(.longBreak)
        #expect(rig.focus.canSkip)
        rig.pass(minutes: 14)
        #expect(rig.focus.engine.phase == .longBreak)
        rig.pass(minutes: 2)
        #expect(rig.focus.engine.phase == .focus)
        rig.focus.prepare(.shortBreak)
        rig.focus.skip()
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .idle)
        #expect(!rig.focus.canSkip)
        rig.focus.skip()
        #expect(rig.focus.engine.status == .idle)
        #expect(rig.focus.engine.finishedInCycle == 1)
        #expect(rig.allSessions.count == 1)
    }

    @Test func passingOverTheLongBreakEndsTheCycle() {
        let rig = Rig { $0.presets[0].sessionsPerCycle = 2 }
        for _ in 1...2 {
            rig.focus.start(.focus)
            rig.pass(minutes: 25)
            rig.focus.stop()
        }
        #expect(rig.focus.engine.phase == .longBreak)
        #expect(rig.focus.engine.finishedInCycle == 2)
        rig.focus.start(.focus)
        #expect(rig.focus.engine.finishedInCycle == 0)
        rig.pass(minutes: 25)
        rig.focus.stop()
        #expect(rig.focus.engine.phase == .shortBreak)
        rig.focus.start(.focus)
        rig.pass(minutes: 25)
        rig.focus.stop()
        #expect(rig.focus.engine.phase == .longBreak)
        rig.pass(minutes: 60)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.finishedInCycle == 0)
    }

    @Test func aLinedUpBreakDoesNotSurviveQuitting() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 26)
        rig.focus.applicationWillQuit()
        #expect(rig.focus.engine.phase == .shortBreak)
        rig.pass(minutes: 1)
        rig.launch()
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .idle)

        // Nor a restart of the Mac in the middle of a session.
        rig.focus.start()
        rig.pass(minutes: 60)
        rig.boot = rig.date
        rig.launch()
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .idle)
    }

    @Test func falseStartsAndDiscardsLeaveNoTrace() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 0.5)
        rig.focus.stop()
        rig.focus.start()
        rig.pass(minutes: 20)
        rig.focus.discard()
        #expect(rig.allSessions.isEmpty)
        #expect(rig.focus.engine.status == .idle)
    }

    @Test func skippingABreakStartsTheNextSession() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.skip()
        rig.pass(minutes: 2)
        rig.focus.skip()
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.minutesLeft == 25)
        #expect(rig.focus.engine.finishedInCycle == 1)
    }

    @Test func addedTimeCounts() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 20)
        rig.focus.extend(minutes: 5)
        #expect(rig.minutesLeft == 10)
        rig.pass(minutes: 10)
        rig.focus.skip()
        #expect(rig.focusSessions[0].active == 30 * 60)
        #expect(rig.focusSessions[0].planned == 30 * 60)
    }

    @Test func extendingAfterTheEndCarriesOn() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 27)
        rig.focus.extend(minutes: 5)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.minutesLeft == 5)
        rig.pass(minutes: 5)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 32 * 60)
    }

    @Test func extendingLeavesOutTimeAway() {
        let rig = Rig { $0.awayMinutes = 5 }
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.leave()
        rig.pass(minutes: 20)
        rig.comeBack()
        rig.focus.extend(minutes: 5)
        #expect(rig.minutesLeft == 5)
        rig.pass(minutes: 5)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 30 * 60)
        #expect(rig.focusSessions[0].planned == 30 * 60)
        #expect(rig.focusSessions[0].pauses.map(\.duration) == [20 * 60])
        #expect(rig.focusSessions[0].end == rig.date)
    }

    @Test func extendingLeavesOutOvertimeIfItDoesNotCount() {
        let rig = Rig { $0.countsOvertime = false }
        rig.focus.start()
        rig.pass(minutes: 35)
        rig.focus.setRemaining(5 * 60)
        rig.pass(minutes: 12)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 30 * 60)
        #expect(rig.focusSessions[0].end == rig.focusSessions[0].start + 40 * 60)
    }

    @Test func commitmentModeHoldsTheSession() {
        let rig = Rig { $0.commitment = true }
        rig.focus.start()
        rig.pass(minutes: 5)
        rig.focus.pause(); rig.focus.skip(); rig.focus.stop(); rig.focus.discard()
        rig.focus.setRemaining(60)
        rig.focus.start(.shortBreak)
        #expect(rig.focus.engine.status == .running)
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.minutesLeft == 20)
        rig.focus.extend(minutes: 5)
        #expect(rig.minutesLeft == 25)
        rig.pass(minutes: 26)
        #expect(rig.focus.engine.status == .overtime)      // time is up, so it lets go
        rig.focus.stop()
        #expect(rig.focus.engine.status == .idle)
    }

    @Test func aShortSleepPausesFocus() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 10)
        rig.sleep(minutes: 8)
        #expect(rig.focus.engine.status == .paused)
        #expect(rig.minutesLeft == 15)
        #expect(rig.events.contains(.paused(automatic: true)))
        rig.focus.resume()
        rig.pass(minutes: 15)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 25 * 60)
    }

    @Test func aLongSleepWaitsForTheUserToo() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 10)
        let shut = rig.date
        rig.sleep(minutes: 600)
        #expect(rig.focus.engine.status == .paused)
        #expect(rig.minutesLeft == 15)
        #expect(rig.focusSessions.isEmpty)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 10 * 60)
        #expect(rig.focusSessions[0].end == shut)
        #expect(!rig.focusSessions[0].completed)
    }

    @Test func aBreakCarriesOnThroughSleep() {
        for (minutes, logged) in [(10, 10), (170, 170), (600, 5)] {      // after hours, only the break that was planned
            let rig = Rig()
            rig.focus.start()
            rig.pass(minutes: 25)
            rig.focus.skip()
            rig.sleep(minutes: Double(minutes))
            #expect(rig.focus.engine.phase == .shortBreak)
            #expect(rig.focus.engine.status == .overtime)
            rig.focus.skip()
            let rest = rig.allSessions.first { $0.phase == .shortBreak }
            #expect(rest?.active == TimeInterval(logged * 60))
            #expect(rest.map { $0.end.timeIntervalSince($0.start) } == TimeInterval(logged * 60))
        }
    }

    @Test func overtimeLeftOvernightIsNotCounted() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 28)
        rig.sleep(minutes: 600)
        #expect(rig.focus.engine.status == .overtime)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 28 * 60)
    }

    @Test func missedRemindersAreLeftOut() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 26)
        rig.events = []
        rig.sleep(minutes: 21)
        rig.pass(minutes: 2)
        func reminders() -> Int { rig.events.filter { if case .overtime = $0 { true } else { false } }.count }
        #expect(reminders() == 0)
        rig.pass(minutes: 2)
        #expect(reminders() == 1)
    }

    @Test func steppingAwayPausesFromTheLastKeyPress() {
        let rig = Rig { $0.awayMinutes = 5 }
        rig.focus.start()
        rig.pass(minutes: 3)
        rig.leave()
        rig.pass(minutes: 2)        // at 5 minutes: idle for 2, so look again 3 minutes later
        #expect(rig.focus.engine.status == .running)
        rig.pass(minutes: 3)
        #expect(rig.focus.engine.status == .paused)
        #expect(rig.minutesLeft == 22)
    }

    @Test func warnsTwoMinutesBefore() {
        let rig = Rig { $0.warnsBeforeEnd = true }
        rig.focus.start()
        rig.pass(minutes: 22.9)
        #expect(!rig.events.contains(.nearlyDone(.focus)))
        rig.pass(minutes: 0.2)
        #expect(rig.events.contains(.nearlyDone(.focus)))
    }

    @Test func picksUpAfterACrash() {
        let rig = Rig()
        rig.focus.title = "Deep"
        rig.focus.start()
        rig.pass(minutes: 10)
        rig.launch()
        #expect(rig.focus.engine.status == .running)
        #expect(rig.focus.title == "Deep")
        #expect(rig.minutesLeft == 15)
        rig.date += 60 * 60
        rig.launch()
        #expect(rig.focus.engine.status == .overtime)
        rig.pass(minutes: 2)
        rig.focus.stop()
        #expect(rig.focusSessions[0].active == 27 * 60)      // not the time nobody was counting
    }

    @Test func overtimeSurvivesACrash() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 36)       // last saved at the second reminder, at 35
        rig.date += 600 * 60
        rig.launch()
        #expect(rig.focus.engine.status == .overtime)
        #expect(rig.events.last == .reachedEnd(.focus))
        #expect(rig.focus.engine.overtime(at: rig.date) == 10 * 60)

        // The same, with the power gone.
        let dark = Rig()
        dark.focus.start()
        dark.pass(minutes: 36)
        dark.boot = dark.date + 5 * 3600
        dark.date += 6 * 3600
        dark.launch()
        #expect(dark.focus.engine.status == .idle)
        #expect(dark.focusSessions[0].active == 35 * 60)
    }

    @Test func aTimerSavedByTheFirstVersionStillOpens() {
        let rig = Rig()
        let start = rig.date.timeIntervalSinceReferenceDate
        rig.defaults.set(Data("""
            {"engine":{"phase":"shortBreak","status":"paused","planned":300,"startedAt":\(start),"pauses":[{"start":\(start + 6)}],"absences":[],"finishedInCycle":1,"frozenRemaining":294},"title":"Old","lastActive":\(start)}
            """.utf8), forKey: "timer")
        rig.launch()
        #expect(rig.focus.engine.phase == .shortBreak)
        #expect(rig.focus.engine.status == .paused)
        #expect(rig.focus.engine.remaining(at: rig.date) == 294)
        #expect(rig.focus.title == "Old")
    }

    @Test func blockingAndSoundComeBackAfterACrash() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 10)
        rig.events = []
        rig.launch()
        #expect(rig.events == [.resumed])

        rig.focus.pause()
        rig.events = []
        rig.launch()
        #expect(rig.events == [.adjusted])      // paused stays paused
        #expect(rig.focus.engine.status == .paused)
    }

    @Test func aSessionThatEndedWhileStintWasGoneStillWaits() {
        let rig = Rig()
        rig.focus.title = "Deep"
        rig.focus.start()
        rig.pass(minutes: 10)
        rig.date += 60 * 60
        rig.events = []
        rig.launch()
        #expect(rig.events == [.adjusted, .reachedEnd(.focus)] || rig.events == [.reachedEnd(.focus)])
        #expect(rig.focusSessions.isEmpty)
        rig.focus.stop()
        #expect(rig.focusSessions.map(\.title) == ["Deep"])
        #expect(rig.focusSessions[0].active == 25 * 60)
    }

    @Test func aRestartCountsOnlyUpToTheRestart() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 3)
        rig.boot = rig.date + 60
        rig.date += 60 * 60
        rig.launch()
        #expect(rig.focusSessions[0].active == 4 * 60)
        #expect(!rig.focusSessions[0].completed)
    }

    @Test func quittingKeepsTheWork() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 9)
        rig.focus.applicationWillQuit()
        #expect(rig.focusSessions[0].active == 9 * 60)
        rig.launch()
        #expect(rig.focus.engine.status == .idle)
    }

    @Test func aCategoryBringsItsDurations() {
        let rig = Rig()
        var category = rig.history.categories[0]
        category.presetID = Preset.deep.id
        rig.history.save(category)
        rig.focus.pick(category.id)
        #expect(rig.minutesLeft == 50)
        rig.focus.start()
        rig.pass(minutes: 50)
        rig.focus.skip()
        #expect(rig.focusSessions[0].categoryID == category.id)
        #expect(rig.minutesLeft == 10)
    }

    @Test func aNoteLandsOnTheSessionJustFinished() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.skip()
        rig.focus.rate(.focused)
        rig.focus.noteDraft = "Got the intro done"
        rig.focus.dismissReflection()
        #expect(rig.focusSessions[0].note == "Got the intro done")
        #expect(rig.focusSessions[0].rating == .focused)
        #expect(rig.focusSessions.count == 1)
        #expect(rig.focus.lastFocus == nil)
    }

    @Test func aHalfTypedNoteIsKeptWhenTheNextSessionBegins() {
        let rig = Rig()
        var told: [String] = []
        rig.focus.onReflection = { told.append($0.note) }
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.skip()
        rig.focus.noteDraft = "Half a tho"
        rig.pass(minutes: 5)
        rig.focus.skip()
        #expect(rig.focus.engine.phase == .focus)
        #expect(rig.focusSessions.map(\.note) == ["Half a tho"])
        #expect(told == ["Half a tho"])
        rig.pass(minutes: 25)
        rig.focus.skip()
        #expect(rig.focusSessions.map(\.note) == ["", "Half a tho"])

        rig.focus.noteDraft = "Typed, then quit"
        rig.focus.applicationWillQuit()
        #expect(rig.focusSessions[0].note == "Typed, then quit")
    }

    @Test func aRatingLeavesLaterEditsAlone() {
        let rig = Rig()
        rig.focus.title = "Tpyo"
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.skip()
        var edited = rig.focusSessions[0]
        edited.title = "Typo"
        edited.active = 20 * 60
        rig.history.save(edited, now: rig.date)
        #expect(rig.focus.lastFocus?.title == "Typo")
        rig.focus.rate(.okay)
        #expect(rig.focusSessions[0].title == "Typo")
        #expect(rig.focusSessions[0].active == 20 * 60)
        #expect(rig.focusSessions[0].rating == .okay)

        rig.history.delete(rig.focusSessions[0], now: rig.date)
        #expect(rig.focus.lastFocus == nil)
        rig.focus.rate(.focused)
        rig.focus.noteDraft = "Too late"
        rig.focus.dismissReflection()
        #expect(rig.focusSessions.isEmpty)
    }

    @Test func anOldCycleIsForgotten() {
        let rig = Rig()
        rig.focus.start()
        rig.pass(minutes: 25)
        rig.focus.stop()
        #expect(rig.focus.engine.finishedInCycle == 1)
        rig.pass(minutes: 5 * 60)
        rig.focus.start()
        #expect(rig.focus.engine.finishedInCycle == 0)
    }

    @Test func customLengthsAreKeptInRange() {
        let rig = Rig()
        rig.focus.start(.focus, minutes: 90, title: "Long one")
        #expect(rig.minutesLeft == 90)
        rig.focus.stop()
        rig.focus.start(.focus, minutes: 100_000)
        #expect(rig.minutesLeft == 180)
        rig.focus.start(.focus, minutes: .max)
        #expect(rig.minutesLeft == 180)
        rig.focus.start(.shortBreak, minutes: .min)
        #expect(rig.minutesLeft == 1)
        rig.focus.start(.focus, minutes: -5)
        #expect(rig.minutesLeft == 1)
    }
}
