import Foundation
import SwiftData

/// Open copies of one repeating task: the same name and the same repeat rule. RTM's export held
/// several open copies of some weekly tasks, and completing one made yet another. RTW keeps one
/// open copy per repeating task, so the Repeating duplicates screen lets me pick which to keep.
@MainActor
struct RepeatDuplicates {
    struct Group: Identifiable {
        var id: String
        var name: String
        /// Earliest due first.
        var copies: [TaskItem]
    }

    private struct Key: Hashable {
        var name: String
        var rule: RepeatRule
    }

    var context: ModelContext

    /// Every set of two or more open copies, by name.
    func groups() -> [Group] {
        let descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { $0.completedAt == nil && !$0.inInbox && $0.repeatRuleData != nil })
        let tasks = (try? context.fetch(descriptor)) ?? []
        var byKey: [Key: [TaskItem]] = [:]
        for task in tasks {
            guard let rule = task.repeatRule else { continue }
            byKey[Key(name: Self.matchName(task.name), rule: rule), default: []].append(task)
        }
        return byKey.values
            .filter { $0.count > 1 }
            .map { copies in
                let sorted = copies.sorted { a, b in
                    let (da, db) = (a.dueDate ?? .distantFuture, b.dueDate ?? .distantFuture)
                    return da != db ? da < db : a.createdAt < b.createdAt
                }
                return Group(id: sorted[0].id.uuidString, name: sorted[0].name, copies: sorted)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Keeps one copy and deletes the others. The kept copy keeps its own due date and takes the
    /// others' tags, notes and checklist ticks.
    func keep(_ keeper: TaskItem, from group: Group, now: Date = .now) throws {
        for copy in group.copies where copy.persistentModelID != keeper.persistentModelID {
            var tags = keeper.tags ?? []
            for tag in copy.tags ?? [] where !tags.contains(where: { $0.persistentModelID == tag.persistentModelID }) {
                tags.append(tag)
            }
            keeper.tags = tags
            for note in copy.notes ?? [] {
                note.task = keeper
            }
            copy.notes = []
            let ticked = Set(copy.checklist.filter(\.done).map(\.text))
            if !ticked.isEmpty {
                keeper.checklist = keeper.checklist.map { item in
                    var item = item
                    if ticked.contains(item.text) { item.done = true }
                    return item
                }
            }
            context.delete(copy)
        }
        keeper.touch(now)
        try context.save()
    }

    /// Names match whatever their case or spacing.
    nonisolated static func matchName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
