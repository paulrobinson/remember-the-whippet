import SwiftUI
import SwiftData

/// The task's tags as chips. Tap a chip's cross to take it off; Add tag picks an existing tag.
struct TagsSection: View {
    let task: TaskItem
    let actions: TaskActions
    @Query(sort: \Tag.name) private var allTags: [Tag]

    var body: some View {
        let onTask = task.sortedTags
        let others = allTags.filter { tag in !onTask.contains { $0.id == tag.id } }
        if !onTask.isEmpty || !others.isEmpty {
        Section("Tags") {
            if !onTask.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(onTask) { tag in
                        Button {
                            actions.remove(tag, from: task)
                        } label: {
                            HStack(spacing: 4) {
                                TagChip(tag: tag)
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove tag \(tag.name)")
                    }
                }
                .padding(.vertical, 4)
            }
            if !others.isEmpty {
                Menu {
                    ForEach(others) { tag in
                        Button([tag.emoji, tag.name].compactMap { $0 }.joined(separator: " ")) {
                            actions.add(tag, to: task)
                        }
                    }
                } label: {
                    Label("Add tag", systemImage: "tag")
                }
            }
        }
        }
    }
}

/// The checklist (the spec's subtasks): tick, edit or swipe to delete each line, and add new ones.
struct ChecklistSection: View {
    let task: TaskItem
    let actions: TaskActions
    @State private var newItem = ""
    @FocusState private var addingFocused: Bool

    var body: some View {
        let items = task.checklist
        Section {
            ForEach(items) { item in
                HStack(spacing: 10) {
                    Button {
                        actions.toggleChecklistItem(item.id, in: task)
                    } label: {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(item.done ? Theme.complete : .secondary)
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.done ? "Untick \(item.text)" : "Tick \(item.text)")

                    ChecklistTextField(text: item.text) { text in
                        actions.renameChecklistItem(item.id, to: text, in: task)
                    }
                    .foregroundStyle(item.done ? .secondary : .primary)
                }
            }
            .onDelete { offsets in
                actions.removeChecklistItems(Set(offsets.map { items[$0].id }), from: task)
            }

            HStack(spacing: 10) {
                Image(systemName: "plus.circle")
                    .foregroundStyle(Theme.accent)
                    .font(.title3)
                TextField("Add item", text: $newItem)
                    .focused($addingFocused)
                    .submitLabel(.next)
                    .onSubmit {
                        actions.addChecklistItem(newItem, to: task)
                        newItem = ""
                        addingFocused = true
                    }
            }
        } header: {
            HStack {
                Text("Checklist")
                Spacer()
                if !items.isEmpty {
                    Text("\(items.filter(\.done).count)/\(items.count) done")
                }
            }
        }
    }
}

/// Edits one checklist line, saving when Return is pressed or focus leaves.
/// Clearing the text removes the line.
private struct ChecklistTextField: View {
    let text: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Item", text: $draft)
            .focused($focused)
            .onAppear { draft = text }
            .onChange(of: text) { _, new in if !focused { draft = new } }
            .onSubmit { save(draft) }
            .onChange(of: focused) { _, isFocused in
                if !isFocused, draft != text { save(draft) }
            }
    }
}

/// Notes, oldest first, each with the day it was added. Swipe to delete; add new ones at the bottom.
struct NotesSection: View {
    let task: TaskItem
    let actions: TaskActions
    let now: Date
    @State private var newNote = ""

    var body: some View {
        let notes = task.sortedNotes
        Section("Notes") {
            ForEach(notes) { note in
                NoteRow(note: note, task: task)
            }
            .onDelete { offsets in
                for index in offsets { actions.deleteNote(notes[index]) }
            }

            VStack(alignment: .trailing, spacing: 8) {
                TextField("Add a note", text: $newNote, axis: .vertical)
                    .lineLimit(1...6)
                if !newNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Add note") {
                        actions.addNote(newNote, to: task, now: now)
                        newNote = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }
}

private struct NoteRow: View {
    @Bindable var note: Note
    let task: TaskItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Note", text: $note.body, axis: .vertical)
                .onChange(of: note.body) { task.touch() }
            Text("Added \(note.createdAt.formatted(.dateTime.day().month(.abbreviated)))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
