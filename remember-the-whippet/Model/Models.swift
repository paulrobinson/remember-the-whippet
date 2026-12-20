import Foundation
import SwiftData

// CloudKit rules for SwiftData: every stored property has a default or is optional,
// every relationship is optional with an inverse, and nothing is marked unique.
// IDs are UUIDs; duplicates from sync are merged in code.

/// One line of a task's checklist (the spec's "subtasks").
nonisolated struct ChecklistItem: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var text: String
    var done = false
}

@Model
final class TaskItem {
    var id: UUID = UUID()
    var name: String = ""
    /// Start of day for date-only due dates; the exact moment when `hasDueTime` is true.
    var dueDate: Date?
    var hasDueTime: Bool = false
    /// 1, 2 or 3; 0 means no priority.
    var priority: Int = 0
    var completedAt: Date?
    var postponeCount: Int = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    /// The checklist and repeat rule are stored as JSON so their shape can grow safely.
    var checklistData: Data?
    var repeatRuleData: Data?
    /// Set on a repeat's next occurrence: the task it was created from, so a completion can be undone.
    var previousOccurrenceID: UUID?
    /// The RTM task id for tasks that came from the importer, so a re-import doesn't duplicate them.
    var rtmID: String?
    /// Added by Claude through the Google Sheet and not yet confirmed. Kept out of every view and count.
    var inInbox: Bool = false
    /// The Inbox row in the sheet this task came from, so a row is never collected twice.
    var inboxRowID: String?

    @Relationship(deleteRule: .nullify, inverse: \Tag.tasks) var tags: [Tag]? = []
    @Relationship(deleteRule: .cascade, inverse: \Note.task) var notes: [Note]? = []

    init(name: String) {
        self.name = name
    }

    var due: DueDate? {
        get { dueDate.map { DueDate(date: $0, hasTime: hasDueTime) } }
        set {
            dueDate = newValue?.date
            hasDueTime = newValue?.hasTime ?? false
        }
    }

    var checklist: [ChecklistItem] {
        get { checklistData.flatMap { try? JSONDecoder().decode([ChecklistItem].self, from: $0) } ?? [] }
        set { checklistData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var repeatRule: RepeatRule? {
        get { repeatRuleData.flatMap { try? JSONDecoder().decode(RepeatRule.self, from: $0) } }
        set { repeatRuleData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var isCompleted: Bool { completedAt != nil }

    var sortedTags: [Tag] {
        (tags ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var sortedNotes: [Note] {
        (notes ?? []).sorted { $0.createdAt < $1.createdAt }
    }

    /// What the core query, sort and grouping code works on.
    var snapshot: TaskSnapshot {
        let items = checklist
        return TaskSnapshot(
            id: id,
            name: name,
            due: due,
            priority: priority,
            tags: sortedTags.map(\.name),
            completedAt: completedAt,
            isRepeating: repeatRuleData != nil,
            notes: sortedNotes.map(\.body),
            checklistTotal: items.count,
            checklistDone: items.filter(\.done).count)
    }

    func touch(_ now: Date = .now) {
        modifiedAt = now
    }
}

@Model
final class Tag {
    var id: UUID = UUID()
    /// Lowercase plain name used by Smart Add and queries, e.g. "shopping".
    var name: String = ""
    /// A `PaletteColour` raw value. Grey when not set.
    var colourName: String = "grey"
    /// Optional emoji shown before the name on chips.
    var emoji: String?
    var tasks: [TaskItem]? = []

    init(name: String, colourName: String = "grey", emoji: String? = nil) {
        self.name = name
        self.colourName = colourName
        self.emoji = emoji
    }
}

@Model
final class Note {
    var id: UUID = UUID()
    var body: String = ""
    var createdAt: Date = Date()
    var task: TaskItem?

    init(body: String, createdAt: Date = .now) {
        self.body = body
        self.createdAt = createdAt
    }
}

@Model
final class SmartList {
    var id: UUID = UUID()
    var name: String = ""
    var query: String = ""
    var sortOrder: Int = 0

    init(name: String, query: String, sortOrder: Int = 0) {
        self.name = name
        self.query = query
        self.sortOrder = sortOrder
    }
}
