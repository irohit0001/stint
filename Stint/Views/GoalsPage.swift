import SwiftUI

/// What to aim for each day, how long sessions are, and what they are sorted by.
struct GoalsPage: View {
    @Environment(\.appModel) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Form {
            goal
            durations
            categories
        }
        .formStyle(.grouped)
        .navigationTitle(Page.goals.name)
    }

    @ViewBuilder private var goal: some View {
        @Bindable var settings = model.settings
        let log = model.log(of: model.windows.navigation.today), minutes = settings.prefs.dailyGoalMinutes, goal = TimeInterval(minutes * 60)
        Section {
            LabeledContent("Focus each day") {
                HStack(spacing: 6) {
                    Text(minutes == 0 ? "No goal" : DurationFormat.short(goal)).monospacedDigit()
                    Stepper("Focus each day", value: $settings.prefs.dailyGoalMinutes, in: 0...720, step: 15).labelsHidden()
                }
            }
            Slider(value: Binding { Double(minutes) } set: { settings.prefs.dailyGoalMinutes = Int(($0 / 15).rounded()) * 15 }, in: 0...720) { Text("Focus each day") } minimumValueLabel: { Text("None") } maximumValueLabel: { Text("12h") }
                .labelsHidden().foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Today")
                    Spacer()
                    Text(progress(log.total, of: goal)).foregroundStyle(.secondary).monospacedDigit()
                }
                SplitBar(pieces: model.pieces(of: log, scheme), whole: goal)
            }
            .accessibilityElement(children: .combine)
        } header: { Text("Daily goal") }
    }

    private func progress(_ done: TimeInterval, of goal: TimeInterval) -> String {
        if goal == 0 { return DurationFormat.short(done) }
        return done >= goal ? "\(DurationFormat.short(done)), goal reached" : "\(DurationFormat.short(done)), \(DurationFormat.short(goal - done)) to go"
    }

    private var durations: some View {
        Section {
            ForEach(model.settings.prefs.presets) { preset in
                let isChosen = preset.id == model.settings.prefs.preset.id
                let users = model.history.categories.filter { $0.presetID == preset.id }.map(\.name)
                Button { model.settings.prefs.presetID = preset.id } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name).fontWeight(isChosen ? .semibold : .regular)
                            Text(preset.summary + (users.isEmpty ? "" : ", used for \(users.formatted(.list(type: .and)))")).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isChosen { Text("Selected").foregroundStyle(.secondary) }
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            }
            Button("Edit Durations…") { model.windows.showSettings(.timer) }
        } header: { Text("Durations") } footer: { if model.focus.engine.isActive { Text("A new choice counts from the next session.") } }
    }

    private var categories: some View {
        Section {
            ForEach(model.history.categories) { category in CategoryRow(category: category) }
            Button("Add Category") {
                let used = Set(model.history.categories.map(\.color))
                let color = [Palette.blue, .teal, .pink, .orange, .purple, .yellow, .indigo, .brown].first { !used.contains($0) } ?? .gray
                model.history.save(Category(name: "New Category", color: color, order: (model.history.categories.map(\.order).max() ?? 0) + 1, updated: .now))
            }
        } header: { Text("Categories") } footer: { Text("Pick durations for a category and Stint switches to them when you choose it. Removing a category keeps its sessions.") }
    }
}

private struct CategoryRow: View {
    @Environment(\.appModel) private var model
    let category: Category
    @State private var name: String

    init(category: Category) {
        self.category = category
        _name = State(initialValue: category.name)
    }

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(Palette.allCases, id: \.self) { color in Button { change { $0.color = color } } label: { Label { Text(color.rawValue.capitalized) } icon: { color.dot } } }
            } label: { Circle().fill(category.color.color).frame(width: 14, height: 14).padding(3).contentShape(.rect) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Color: \(category.color.rawValue)")
            TextField("Name", text: $name).labelsHidden().onSubmit(rename).onDisappear(perform: rename)
            Picker("Durations", selection: Binding { category.presetID } set: { id in change { $0.presetID = id } }) {
                Text("Any durations").tag(UUID?.none)
                ForEach(model.settings.prefs.presets) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            .labelsHidden().fixedSize()
            Button("Remove", systemImage: "minus.circle") {
                if model.focus.categoryID == category.id { model.focus.pick(nil) }
                change { $0.deleted = true }
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
        }
    }

    private func rename() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty, clean != category.name, model.history.category(category.id) != nil { change { $0.name = clean } }
    }

    private func change(_ edit: (inout Category) -> Void) {
        var copy = category
        edit(&copy)
        model.history.save(copy)
    }
}
