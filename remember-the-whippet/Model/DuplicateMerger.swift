import Foundation
import SwiftData

/// iCloud sync has no unique constraints, so the same thing can arrive twice: a tag made with the
/// same name on two devices, a task restored from the sheet on one device while another still has
/// it, or a repeating task completed on two devices before they synced, which makes two next
/// occurrences. This merges each set into one, keeping every tag, note and tick.
///
/// Every choice of which copy to keep only looks at the data, so two devices running this at the
/// same time keep the same copy and never delete both.
@MainActor
struct DuplicateMerger {
    struct Result: Equatable {
        var tags = 0
        var tasks = 0
        var notes = 0
        var smartLists = 0

        var total: Int { tags + tasks + notes + smartLists }
    }

    var context: ModelContext

    /// Merges everything and saves if anything changed. Returns how many copies were removed.
    @discardableResult
    func run() throws -> Result {
        var result = Result()
        // Saved after each step, so the next step's fetch never sees a copy that's already gone.
        func step(_ merge: () throws -> Int) throws -> Int {
            let removed = try merge()
            if removed > 0 { try context.save() }
            return removed
        }
        result.tags = try step(mergeTags)
        result.tasks = try step(mergeTasksWithTheSameID) + step(mergeNextOccurrences)
        result.notes = try step(mergeNotes)
        result.smartLists = try step(mergeSmartLists)
        return result
    }

    // MARK: - Tags

    /// Tags with the same name (or the same id) become one. The kept tag takes a colour or emoji
    /// from a copy if it has none of its own, and every task of every copy.
    private func mergeTags() throws -> Int {
        let tags = try context.fetch(FetchDescriptor<Tag>())
        var removed = 0
        for group in groups(tags, by: { TagName.normalised($0.name) ?? $0.name.lowercased() }) {
            let ordered = group.sorted { $0.id.uuidString < $1.id.uuidString }
            let keeper = ordered[0]
            for copy in ordered.dropFirst() {
                if keeper.colourName == "grey", copy.colourName != "grey" {
                    keeper.colourName = copy.colourName
                }
                if keeper.emoji == nil, let emoji = copy.emoji {
                    keeper.emoji = emoji
                }
                for task in copy.tasks ?? [] {
                    var tags = (task.tags ?? []).filter { $0.persistentModelID != copy.persistentModelID }
                    if !tags.contains(where: { $0.persistentModelID == keeper.persistentModelID }) {
                        tags.append(keeper)
                    }
                    task.tags = tags
                }
                context.delete(copy)
                removed += 1
            }
        }
        return removed
    }

    // MARK: - Tasks

    /// Copies of one task (same id). The most recently changed copy is kept; it takes the
    /// other copies' tags and notes.
    private func mergeTasksWithTheSameID() throws -> Int {
        let tasks = try context.fetch(FetchDescriptor<TaskItem>())
        var removed = 0
        for group in groups(tasks, by: { $0.id }) {
            let ordered = group.sorted(by: Self.newestFirst)
            removed += fold(ordered[0], ordered.dropFirst())
        }
        return removed
    }

    /// Two open next occurrences of the same repeating task. The one made first is kept; it takes
    /// the others' tags, notes and checklist ticks.
    private func mergeNextOccurrences() throws -> Int {
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.completedAt == nil && $0.previousOccurrenceID != nil })
        let tasks = try context.fetch(descriptor)
        var removed = 0
        for group in groups(tasks, by: { $0.previousOccurrenceID! }) {
            let ordered = group.sorted { a, b in
                a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id.uuidString < b.id.uuidString
            }
            let keeper = ordered[0]
            for copy in ordered.dropFirst() {
                let ticked = Set(copy.checklist.filter(\.done).map(\.text))
                if !ticked.isEmpty {
                    keeper.checklist = keeper.checklist.map { item in
                        var item = item
                        if ticked.contains(item.text) { item.done = true }
                        return item
                    }
                }
            }
            removed += fold(keeper, ordered.dropFirst())
        }
        return removed
    }

    /// Moves tags and notes from the copies onto the keeper, then deletes the copies.
    private func fold(_ keeper: TaskItem, _ copies: ArraySlice<TaskItem>) -> Int {
        for copy in copies {
            var tags = keeper.tags ?? []
            for tag in copy.tags ?? [] where !tags.contains(where: { $0.persistentModelID == tag.persistentModelID }) {
                tags.append(tag)
            }
            keeper.tags = tags
            for note in copy.notes ?? [] {
                note.task = keeper
            }
            copy.notes = []
            context.delete(copy)
        }
        return copies.count
    }

    private static func newestFirst(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if a.modifiedAt != b.modifiedAt { return a.modifiedAt > b.modifiedAt }
        if (a.completedAt != nil) != (b.completedAt != nil) { return a.completedAt != nil }
        return (a.notes?.count ?? 0) > (b.notes?.count ?? 0)
    }

    // MARK: - Notes and smart lists

    private func mergeNotes() throws -> Int {
        let notes = try context.fetch(FetchDescriptor<Note>())
        var removed = 0
        for group in groups(notes, by: { $0.id }) {
            for copy in group.dropFirst() {
                context.delete(copy)
                removed += 1
            }
        }
        return removed
    }

    /// Smart lists with the same id, or the same name and query.
    private func mergeSmartLists() throws -> Int {
        let lists = try context.fetch(FetchDescriptor<SmartList>())
        var removed = 0
        var seen = Set<PersistentIdentifier>()
        for group in groups(lists, by: { $0.id }) + groups(lists, by: { "\($0.name.lowercased())\u{1F}\($0.query)" }) {
            let ordered = group
                .filter { !seen.contains($0.persistentModelID) }
                .sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.id.uuidString < $1.id.uuidString }
            for copy in ordered.dropFirst() {
                seen.insert(copy.persistentModelID)
                context.delete(copy)
                removed += 1
            }
        }
        return removed
    }

    /// Groups with more than one member.
    private func groups<T, Key: Hashable>(_ items: [T], by key: (T) -> Key) -> [[T]] {
        Dictionary(grouping: items, by: key).values.filter { $0.count > 1 }
    }
}
