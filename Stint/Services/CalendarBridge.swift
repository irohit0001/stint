import AppKit
import EventKit
import Observation

/// Writes finished focus sessions to Apple Calendar and reads the day's events back.
@Observable final class CalendarBridge {
    struct Item: Identifiable, Hashable { var id: String; var title: String; var start: Date; var end: Date; var color: NSColor }
    struct Choice: Identifiable, Hashable { var id: String; var name: String; var account: String }

    private(set) var isAllowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    private(set) var problem: String?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let history: HistoryStore
    /// Made on first use: without a calendar chosen, EventKit is never started.
    @ObservationIgnored private lazy var store = EKEventStore()

    #if DEBUG
    static var sample: ((DateInterval) -> [Item])?
    #endif

    static var wasDenied: Bool { [.denied, .restricted, .writeOnly].contains(EKEventStore.authorizationStatus(for: .event)) }

    init(focus: FocusController, settings: SettingsStore, history: HistoryStore) {
        self.settings = settings
        self.history = history
        focus.observe { [weak self] event in
            if case .finished(.focus, _, let session?) = event { self?.write(session) }
        }
        focus.onReflection = { [weak self] session in
            guard let self, isAllowed, !find(session).isEmpty else { return }      // no event was made, or the user deleted it
            write(session)
        }
    }

    func requestAccess() async -> Bool {
        problem = nil
        do { isAllowed = try await store.requestFullAccessToEvents() } catch { problem = error.localizedDescription }
        return isAllowed
    }

    func choices() -> [Choice] {
        guard isAllowed else { return [] }
        return store.calendars(for: .event).filter(\.allowsContentModifications)
            .map { Choice(id: $0.calendarIdentifier, name: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.name) < ($1.account, $1.name) }
    }

    /// Adds the session, or updates its event if it is already there. With a long pause in between it takes two.
    /// `original` is the session before an edit, since its events sit at the old time.
    func write(_ session: Session, replacing original: Session? = nil) {
        guard isAllowed, session.phase == .focus, let id = settings.prefs.calendarID else { return }
        guard let calendar = store.calendar(withIdentifier: id) else {
            problem = "The calendar you chose no longer exists. Pick another one."
            return
        }
        let old = find(original ?? session), parts = session.stretches(withoutPausesOf: TimerEngine.longPause)
        let category = history.category(session.categoryID)?.name
        do {
            for (index, part) in parts.enumerated() {
                let event = index < old.count ? old[index] : EKEvent(eventStore: store)
                event.calendar = event.calendar ?? calendar
                event.title = session.title.isEmpty ? category ?? "Focus" : session.title
                event.startDate = part.start
                event.endDate = part.end
                event.notes = session.note.isEmpty ? nil : session.note
                event.url = Self.link(session)
                event.availability = .busy
                try store.save(event, span: .thisEvent)
            }
            for event in old.dropFirst(parts.count) { try store.remove(event, span: .thisEvent) }
            problem = nil
        } catch { problem = "Could not add the session to your calendar: \(error.localizedDescription)" }
    }

    func remove(_ session: Session) {
        guard isAllowed else { return }
        do { for event in find(session) { try store.remove(event, span: .thisEvent) } } catch { problem = "Could not remove the calendar event: \(error.localizedDescription)" }
    }

    /// The day's events, without the ones Stint wrote itself.
    func events(on day: DateInterval) -> [Item] {
        #if DEBUG
        if let sample = Self.sample { return sample(day) }
        #endif
        guard isAllowed, settings.prefs.showsEvents else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: day.start, end: day.end, calendars: nil))
            .filter { !$0.isAllDay && $0.url?.scheme != "stint" }
            .map { Item(id: "\($0.eventIdentifier ?? "")\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Event", start: $0.startDate, end: $0.endDate, color: $0.calendar.color) }
    }

    private func find(_ session: Session) -> [EKEvent] {
        let window = store.predicateForEvents(withStart: session.start - 60, end: session.end + 60, calendars: nil)
        return store.events(matching: window).filter { $0.url == Self.link(session) }.sorted { $0.startDate < $1.startDate }
    }

    private static func link(_ session: Session) -> URL { URL(string: "stint://session/\(session.id.uuidString)")! }
}
