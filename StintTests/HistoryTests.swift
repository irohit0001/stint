import Foundation
import Testing

private let base = Date(timeIntervalSince1970: 1_800_000_000)

private func session(_ minutes: Double = 25, at start: Date = base, title: String = "", category: UUID? = nil, phase: Phase = .focus) -> Session {
    Session(phase: phase, title: title, categoryID: category, start: start, end: start + minutes * 60, active: minutes * 60,
            planned: 1500, completed: minutes >= 25, updated: start, device: "a")
}

@MainActor struct HistoryTests {
    let store = try! HistoryStore(path: ":memory:", device: "a")

    @Test func everythingSurvivesARoundTrip() {
        var original = session(title: "Ünïcode, \"quotes\" and 🍅", category: store.categories[0].id)
        original.note = "line one\nline two"
        original.rating = .okay
        original.pauses = [Pause(start: base + 60, end: base + 120)]
        store.save(original, now: base)
        let back = store.session(original.id)!
        #expect(back == { var copy = original; copy.updated = base; return copy }())
    }

    @Test func searchTreatsSymbolsAsText() {
        store.save(session(title: "100% done"))
        store.save(session(title: "1000 done"))
        store.save(session(title: "a_b"))
        store.save(session(title: "axb"))
        #expect(store.sessions(matching: "100%").count == 1)
        #expect(store.sessions(matching: "a_b").count == 1)
        #expect(store.sessions(matching: "DONE").count == 2)
        #expect(store.sessions(matching: "'; DROP TABLE session; --").isEmpty)
        #expect(store.sessions().count == 4)
    }

    @Test func deletedSessionsAreGoneAndTheirTextToo() {
        let one = session(title: "secret")
        store.save(one)
        store.delete(one)
        #expect(store.sessions().isEmpty)
        #expect(store.recentTitles().isEmpty)
        #expect(!store.allRecords().contains { $0.session?.title == "secret" })
    }

    @Test func recentTitlesComeNewestFirstWithoutRepeats() {
        store.save(session(at: base, title: "old"))
        store.save(session(at: base + 9000, title: "new"))
        store.save(session(at: base + 4000, title: "old"))
        #expect(store.recentTitles() == ["new", "old"])
    }

    @Test func twoMacsEndUpTheSameWhateverTheOrder() throws {
        let other = try HistoryStore(path: ":memory:", device: "b")
        let shared = session(title: "first")
        store.save(shared, now: base)
        other.merge(store.allRecords())
        var edited = shared
        edited.title = "edited on b"
        other.save(edited, now: base + 100)
        store.save(session(at: base + 50_000, title: "only on a"), now: base + 50)

        let fromA = store.allRecords(), fromB = other.allRecords()
        #expect(store.merge(fromB) == 1)
        #expect(other.merge(fromA) == 1)
        #expect(store.merge(fromB) == 0)
        #expect(store.sessions().map(\.title) == other.sessions().map(\.title))
        #expect(store.sessions().map(\.title) == ["only on a", "edited on b"])
        #expect(store.categories.count == 3)
    }

    @Test func aDeletionBeatsAnOlderEdit() throws {
        let other = try HistoryStore(path: ":memory:", device: "b")
        let shared = session(title: "x")
        store.save(shared, now: base)
        other.merge(store.allRecords())
        other.save(shared, now: base + 10)
        store.delete(shared, now: base + 20)
        store.merge(other.allRecords())
        other.merge(store.allRecords())
        #expect(store.sessions().isEmpty && other.sessions().isEmpty)
    }

    @Test func mergedRecordsAreNotReportedAsLocalChanges() throws {
        let other = try HistoryStore(path: ":memory:", device: "b")
        other.save(session())
        var reported = 0
        store.onLocalChange = { _ in reported += 1 }
        store.merge(other.allRecords())
        #expect(reported == 0)
        store.save(session(at: base + 5000))
        #expect(reported == 1)
    }

    @Test func aBackupCanBeReadBackIn() throws {
        store.save(session(title: "keep me"), now: base)
        let data = try Exporter.json(store.sessions(focusOnly: false), categories: store.categories)
        let fresh = try HistoryStore(path: ":memory:", device: "c")
        fresh.merge(try Exporter.records(fromJSON: data))
        #expect(fresh.sessions().map(\.title) == ["keep me"])
        #expect(throws: (any Error).self) { try Exporter.records(fromJSON: Data("not json".utf8)) }
    }

    @Test func aBackupBringsBackWhatWasDeleted() throws {
        let one = session(title: "one"), two = session(at: base + 9000, title: "two")
        store.save(one, now: base)
        store.save(two, now: base)
        let backup = try Exporter.records(fromJSON: try Exporter.json(store.sessions(focusOnly: false), categories: store.categories))
        store.deleteEverything(now: base + 100)
        #expect(store.sessions().isEmpty)

        var reported = 0
        store.onLocalChange = { _ in reported += 1 }
        #expect(store.restore(backup, now: base + 200) == 2)
        #expect(store.sessions().map(\.title) == ["two", "one"])
        #expect(reported == 2)      // so other Macs get them back too
        #expect(store.restore(backup, now: base + 300) == 0)

        var edited = one
        edited.title = "one, edited"
        store.save(edited, now: base + 400)
        #expect(store.restore(backup, now: base + 500) == 0)
        #expect(store.session(one.id)?.title == "one, edited")
    }

    @Test func spreadsheetsGetWellFormedRows() {
        var one = session(title: "Plan, then \"write\"", category: store.categories[0].id)
        one.note = "two\nlines"
        one.pauses = [Pause(start: base, end: base + 90)]
        let csv = Exporter.csv([one], categories: store.categories, timeZone: .gmt)
        let expected = "Title,Category,Type,Completed,Start,End,Minutes,Paused minutes,Planned minutes,Focus rating,Notes\r\n"
            + "\"Plan, then \"\"write\"\"\",Work,Focus,Yes,2027-01-15 08:00:00,2027-01-15 08:25:00,25,1.5,25,,\"two\nlines\"\r\n"
        #expect(csv == expected)
    }

    @Test func aFileOnDiskOpensAgain() throws {
        let path = NSTemporaryDirectory() + "stint-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        do { try HistoryStore(path: path, device: "a").save(session(title: "kept")) }
        #expect(try HistoryStore(path: path, device: "a").sessions().map(\.title) == ["kept"])
        #expect(throws: (any Error).self) { try HistoryStore(path: "/nonexistent/folder/x.sqlite", device: "a") }
    }
}
