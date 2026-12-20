import SwiftUI
import SwiftData

/// Settings › Repeating duplicates: open copies of one repeating task, so I can keep just one.
struct RepeatDuplicatesView: View {
    @Environment(\.modelContext) private var context
    @State private var groups: [RepeatDuplicates.Group] = []
    @State private var choice: Choice?
    @State private var failure: String?

    private struct Choice: Identifiable {
        var group: RepeatDuplicates.Group
        var keeper: TaskItem
        var id: PersistentIdentifier { keeper.persistentModelID }
    }

    var body: some View {
        List {
            if groups.isEmpty {
                ContentUnavailableView("No duplicates", systemImage: "checkmark.circle",
                                       description: Text("Every repeating task has one open copy."))
            }
            ForEach(groups) { group in
                Section {
                    ForEach(group.copies, id: \.persistentModelID) { copy in
                        Button {
                            choice = Choice(group: group, keeper: copy)
                        } label: {
                            CopyRow(task: copy)
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text("\(group.name) · \(group.copies.count) copies")
                }
            }
        }
        .navigationTitle("Repeating duplicates")
        .onAppear(perform: reload)
        .confirmationDialog("Keep this copy?", isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }),
                            titleVisibility: .visible, presenting: choice) { choice in
            let others = choice.group.copies.count - 1
            Button("Keep it and delete \(others == 1 ? "the other" : "\(others) others")", role: .destructive) {
                keep(choice)
            }
        } message: { _ in
            Text("Notes, ticks and tags from the other copies move onto the one you keep.")
        }
        .alert("Couldn't tidy up", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func reload() {
        groups = RepeatDuplicates(context: context).groups()
    }

    private func keep(_ choice: Choice) {
        do {
            try RepeatDuplicates(context: context).keep(choice.keeper, from: choice.group)
        } catch {
            failure = error.localizedDescription
        }
        reload()
    }
}

private struct CopyRow: View {
    let task: TaskItem

    var body: some View {
        let calendar = RTWCalendar.make()
        let formatter = DueFormatter(calendar: calendar, now: .now)
        let notes = task.notes?.count ?? 0
        let checklist = task.checklist
        VStack(alignment: .leading, spacing: 4) {
            Text(task.due.map { "Due \(formatter.label($0))" } ?? "No due date")
                .font(.body.weight(.medium))
            Text(details(notes: notes, checklist: checklist))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func details(notes: Int, checklist: [ChecklistItem]) -> String {
        var parts = ["Added \(task.createdAt.formatted(.dateTime.day().month(.abbreviated).year()))"]
        if notes > 0 { parts.append(notes == 1 ? "1 note" : "\(notes) notes") }
        if !checklist.isEmpty { parts.append("\(checklist.filter(\.done).count)/\(checklist.count) ticked") }
        if !(task.tags ?? []).isEmpty { parts.append(task.sortedTags.map(\.name).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}
