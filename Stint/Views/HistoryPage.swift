import SwiftUI
import UniformTypeIdentifiers

/// Every focus session, newest first.
struct HistoryPage: View {
    @Environment(\.appModel) private var model
    @State private var search = ""
    @State private var category: UUID?
    @State private var limit = 200
    @State private var selection: UUID?
    @State private var editing: Session?
    @State private var deleting: Session?

    var body: some View {
        _ = (model.history.revision, model.windows.navigation.today)
        let sessions = model.history.sessions(category: category, matching: search, limit: limit)
        let days = Dictionary(grouping: sessions) { Calendar.current.startOfDay(for: $0.start) }.sorted { $0.key > $1.key }

        return List(selection: $selection) {
            ForEach(days, id: \.key) { day, sessions in
                Section {
                    ForEach(sessions) { session in
                        SessionRow(session: session, category: model.history.category(session.categoryID)).tag(session.id)
                    }
                } header: {
                    HStack {
                        Text(title(of: day))
                        Spacer()
                        Text(DurationFormat.short(sessions.reduce(0) { $0 + $1.active })).monospacedDigit()
                    }
                }
            }
            if sessions.count == limit { Button("Show Older Sessions") { limit += 400 }.buttonStyle(.link).frame(maxWidth: .infinity) }
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let session = ids.first.flatMap(model.history.session) {
                Button("Edit…") { editing = session }
                Button("Start Again") { model.focus.start(.focus, title: session.title, categoryID: .some(session.categoryID)) }.disabled(!model.focus.canInterrupt)
                Divider()
                Button("Delete…", role: .destructive) { deleting = session }
            }
        } primaryAction: { ids in editing = ids.first.flatMap(model.history.session) }
        .onDeleteCommand { deleting = selection.flatMap(model.history.session) }
        .overlay {
            if sessions.isEmpty {
                if search.isEmpty, category == nil {
                    ContentUnavailableView("No Sessions Yet", systemImage: "timer", description: Text("Finish a focus session of a minute or more and it shows up here."))
                } else { ContentUnavailableView.search(text: search) }
            }
        }
        .searchable(text: $search, prompt: "Titles and notes")
        .navigationTitle("History")
        .toolbar {
            ToolbarItem {
                Picker("Category", selection: $category) {
                    Text("All Categories").tag(UUID?.none)
                    Divider()
                    ForEach(model.history.categories) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                .pickerStyle(.menu)
            }
            ToolbarItem { ExportMenu(sessions: { model.history.sessions(focusOnly: false, category: category, matching: search) }) }
            ToolbarItem { Button("Add Session", systemImage: "plus") { editing = .blank(on: .now, device: model.history.device) } }
        }
        .sheet(item: $editing) { SessionEditor(session: $0) }
        .confirmsDeletion(of: $deleting)
    }

    private func title(of day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }
}

private struct DeletionDialog: ViewModifier {
    @Binding var session: Session?
    @Environment(\.appModel) private var model

    func body(content: Content) -> some View {
        content.confirmationDialog(session?.phase.isBreak == true ? "Delete this break?" : "Delete this session?", isPresented: Binding { session != nil } set: { if !$0 { session = nil } }, presenting: session) { session in
            Button("Delete", role: .destructive) { model.calendar.remove(session); model.history.delete(session) }
        } message: { session in
            Text("\(session.title.isEmpty ? session.phaseName : session.title), \(DurationFormat.short(session.active)) on \(session.start.formatted(date: .abbreviated, time: .shortened)). You can't undo this.")
        }
    }
}

extension View {
    /// Asks before a session goes for good.
    func confirmsDeletion(of session: Binding<Session?>) -> some View { modifier(DeletionDialog(session: session)) }
}

struct SessionRow: View {
    let session: Session
    let category: Category?

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(category?.color.color ?? .orange).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title.isEmpty ? category?.name ?? "Focus" : session.title).lineLimit(1)
                if !session.note.isEmpty { Text(session.note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if let rating = session.rating { Image(systemName: rating.symbol).foregroundStyle(.secondary).help(rating.name).accessibilityLabel(rating.name) }
            if !session.completed { Text("Ended early").font(.caption).foregroundStyle(.secondary) }
            Text("\(session.start.formatted(date: .omitted, time: .shortened)) – \(session.end.formatted(date: .omitted, time: .shortened))").foregroundStyle(.secondary).monospacedDigit()
            Text(DurationFormat.short(session.active)).monospacedDigit().fontWeight(.medium).frame(width: 64, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

/// Saves sessions as a spreadsheet or a backup.
struct ExportMenu: View {
    @Environment(\.appModel) private var model
    let sessions: () -> [Session]
    @State private var file: ExportFile?
    @State private var problem: String?

    var body: some View {
        Menu("Export", systemImage: "square.and.arrow.up") {
            Button("Spreadsheet (CSV)…") { file = ExportFile(data: Data(Exporter.csv(sessions(), categories: model.history.categories).utf8), type: .commaSeparatedText) }
            Button("Backup (JSON)…") {
                do { file = ExportFile(data: try Exporter.json(sessions(), categories: model.history.categories), type: .json) } catch { problem = error.localizedDescription }
            }
        }
        .fileExporter(isPresented: Binding { file != nil } set: { if !$0 { file = nil } }, document: file, contentType: file?.type ?? .data,
                      defaultFilename: "Stint \(Date.now.formatted(.iso8601.year().month().day()))") { result in
            if case .failure(let error) = result { problem = error.localizedDescription }
        }
        .alert("Could not export", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem ?? "") }
    }
}

nonisolated struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText, .json]
    var data: Data
    var type: UTType

    init(data: Data, type: UTType) { (self.data, self.type) = (data, type) }
    init(configuration: ReadConfiguration) throws { (data, type) = (configuration.file.regularFileContents ?? Data(), configuration.contentType) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Changes a session or a break, or adds one that wasn't timed.
struct SessionEditor: View {
    @Environment(\.appModel) private var model
    @Environment(\.dismiss) private var dismiss
    private let original: Session
    @State private var draft: Session
    @State private var minutes: Double

    init(session: Session) {
        original = session
        _draft = State(initialValue: session)
        _minutes = State(initialValue: (session.active / 60).rounded())
    }

    var body: some View {
        let exists = model.history.session(original.id) != nil, isFocus = draft.phase == .focus
        Form {
            if !exists {
                Picker("Type", selection: $draft.phase) {
                    Text("Focus").tag(Phase.focus)
                    Text("Break").tag(Phase.shortBreak)
                }
                .pickerStyle(.segmented)
            }
            if isFocus {
                TextField("Title", text: $draft.title, prompt: Text("What you worked on"))
                Picker("Category", selection: $draft.categoryID) {
                    Text("None").tag(UUID?.none)
                    ForEach(model.history.categories) { category in Label { Text(category.name) } icon: { category.color.dot }.tag(UUID?.some(category.id)) }
                }
            }
            DatePicker("Started", selection: $draft.start, in: ...Date.now)
            LabeledContent(isFocus ? "Focused for" : "Length") {
                HStack(spacing: 6) {
                    TextField("Minutes", value: $minutes, format: .number.precision(.fractionLength(0))).labelsHidden().multilineTextAlignment(.trailing).frame(width: 56)
                    Text("minutes")
                    Stepper("Minutes", value: $minutes, in: 1...600, step: 5).labelsHidden()
                }
            }
            if isFocus {
                Picker("How it went", selection: $draft.rating) {
                    Text("Not rated").tag(Rating?.none)
                    ForEach(Rating.allCases, id: \.self) { Text($0.name).tag(Rating?.some($0)) }
                }
            }
            TextField("Note", text: $draft.note, axis: .vertical).lineLimit(3...6)
        }
        .formStyle(.grouped)
        .frame(width: 440, height: !isFocus ? 300 : exists ? 400 : 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button(exists ? "Save" : "Add", action: save).disabled(minutes < 1 || minutes > 600) }
        }
    }

    private func save() {
        let active = minutes.rounded() * 60
        // Leave the exact seconds alone unless the length was really changed.
        if active != (original.active / 60).rounded() * 60 { draft.active = active }
        if draft.start != original.start || draft.active != original.active {
            let paused = draft.pauses.reduce(0) { $0 + ($1.end ?? $1.start).timeIntervalSince($1.start) }
            let shift = draft.start.timeIntervalSince(original.start)
            draft.pauses = draft.pauses.map { Pause(start: $0.start + shift, end: $0.end.map { $0 + shift }) }
            draft.end = draft.start + draft.active + paused
        }
        // A break added by hand had no planned length, and nothing a break doesn't have.
        if draft.phase.isBreak, !original.phase.isBreak { (draft.title, draft.categoryID, draft.rating, draft.planned) = ("", nil, nil, TimerEngine.noEnd) }
        model.history.save(draft)
        model.calendar.write(draft, replacing: original)
        dismiss()
    }
}
