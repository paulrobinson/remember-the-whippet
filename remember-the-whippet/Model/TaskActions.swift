import Foundation
import SwiftData

/// The things you can do to tasks, kept out of the views so they can be tested.
@MainActor
struct TaskActions {
    var context: ModelContext
    var calendar: Calendar = RTWCalendar.make()

    /// Marks a task done. For a repeating task, creates the next occurrence with the same
    /// name, priority, tags and rule, and the checklist copied with every tick cleared.
    /// Notes stay on the completed task. Returns the new occurrence, if any.
    @discardableResult
    func complete(_ task: TaskItem, now: Date = .now) -> TaskItem? {
        guard !task.isCompleted else { return nil }
        task.completedAt = now
        task.touch(now)

        guard let rule = task.repeatRule else { return nil }
        let next = TaskItem(name: task.name)
        next.priority = task.priority
        next.repeatRule = rule
        next.checklist = task.checklist.map { ChecklistItem(text: $0.text) }
        next.due = RepeatScheduler(calendar: calendar).nextDue(current: task.due, completedAt: now, rule: rule)
        next.previousOccurrenceID = task.id
        next.createdAt = now
        next.touch(now)
        context.insert(next)
        next.tags = task.tags
        return next
    }

    /// Undoes a completion, removing the next occurrence it created.
    func uncomplete(_ task: TaskItem, now: Date = .now) {
        guard task.isCompleted else { return }
        task.completedAt = nil
        task.touch(now)
        let id = task.id
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.previousOccurrenceID == id })
        for spawned in (try? context.fetch(descriptor)) ?? [] where !spawned.isCompleted {
            context.delete(spawned)
        }
    }

    /// Moves a task on by one day without changing its repeat rule.
    func postpone(_ task: TaskItem, now: Date = .now) {
        task.due = RepeatScheduler(calendar: calendar).postponed(task.due, now: now)
        task.postponeCount += 1
        task.touch(now)
    }

    /// Adds a task from a Smart Add line. Tags that don't exist yet are created (grey).
    @discardableResult
    func add(line: String, now: Date = .now) -> TaskItem? {
        let parsed = SmartAddParser(calendar: calendar, now: now).parse(line)
        let name = parsed.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let task = TaskItem(name: name)
        task.due = parsed.due
        task.priority = parsed.priority
        task.repeatRule = parsed.repeatRule
        task.createdAt = now
        task.touch(now)
        context.insert(task)
        task.tags = parsed.tags.map { tag(named: $0) }
        return task
    }

    /// The tag with this name, created if needed.
    func tag(named rawName: String) -> Tag {
        let name = rawName.lowercased()
        let descriptor = FetchDescriptor<Tag>(predicate: #Predicate { $0.name == name })
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let tag = Tag(name: name)
        context.insert(tag)
        return tag
    }

    func delete(_ task: TaskItem) {
        context.delete(task)
    }
}
