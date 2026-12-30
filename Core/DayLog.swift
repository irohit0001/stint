import Foundation

/// One day, split by what the time went to.
nonisolated struct DayLog: Equatable, Sendable {
    /// The focus time of one category, or all breaks together.
    struct Part: Identifiable, Equatable, Sendable {
        enum Kind: Hashable, Sendable {
            case focus(UUID?)
            case breaks
        }

        var kind: Kind
        /// In the order they happened.
        var sessions: [Session]
        var seconds: TimeInterval { sessions.reduce(0) { $0 + $1.active } }
        var id: Kind { kind }
    }

    /// In the user's own order of categories, so a colour doesn't move when another one overtakes it. Time without a category comes last.
    var focus: [Part]
    var breaks: Part?
    /// Everything as it happened, breaks included.
    var sessions: [Session]

    var total: TimeInterval { focus.reduce(0) { $0 + $1.seconds } }
    var count: Int { focus.reduce(0) { $0 + $1.sessions.count } }

    init(_ all: [Session], categories: [Category]) {
        sessions = all.filter { !$0.deleted }.sorted { $0.start < $1.start }
        let known = Set(categories.map(\.id))
        // A category that was removed keeps its time, but there is nothing left to tell it apart by.
        let groups = Dictionary(grouping: sessions.filter { $0.phase == .focus }) { $0.categoryID.flatMap { known.contains($0) ? $0 : nil } }
        focus = (categories.map { UUID?.some($0.id) } + [nil]).compactMap { id in groups[id].map { Part(kind: .focus(id), sessions: $0) } }
        let rests = sessions.filter(\.phase.isBreak)
        breaks = rests.isEmpty ? nil : Part(kind: .breaks, sessions: rests)
    }
}
