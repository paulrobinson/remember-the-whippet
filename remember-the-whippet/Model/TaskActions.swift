import Foundation
import SwiftData

/// The things you can do to tasks, kept out of the views so they can be tested.
@MainActor
struct TaskActions {
    var context: ModelContext
    var calendar: Calendar = RTWCalendar.make()
    /// Where completions are logged (the Google Sheet's Completed tab).
    var log: (any CompletionRecording)? = nil

    /// Marks a task done. For a repeating task, creates the next occurrence with the same
    /// name, priority, tags and rule, and the checklist copied with every tick cleared.
    /// Notes stay on the completed task. Returns the new occurrence, if any.
    @discardableResult
    func complete(_ task: TaskItem, now: Date = .now) -> TaskItem? {
        guard !task.isCompleted else { return nil }
        task.completedAt = now
        task.touch(now)
        log?.record(task, now: now)

        guard let rule = task.repeatRule else { return nil }
        let nextDue = RepeatScheduler(calendar: calendar).nextDue(current: task.due, completedAt: now, rule: rule)
        // An open copy of this task already waiting at or after the next date is the next one.
        if hasOpenCopy(of: task, rule: rule, dueOnOrAfter: nextDue) { return nil }
        let next = TaskItem(name: task.name)
        next.priority = task.priority
        next.repeatRule = rule
        next.checklist = task.checklist.map { ChecklistItem(text: $0.text) }
        next.due = nextDue
        next.previousOccurrenceID = task.id
        next.createdAt = now
        next.touch(now)
        context.insert(next)
        next.tags = task.tags
        return next
    }

    /// Whether another open copy of a repeating task (same name and rule) is due on or after `due`.
    private func hasOpenCopy(of task: TaskItem, rule: RepeatRule, dueOnOrAfter due: DueDate?) -> Bool {
        let id = task.id
        let descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { $0.completedAt == nil && !$0.inInbox && $0.repeatRuleData != nil && $0.id != id })
        let name = RepeatDuplicates.matchName(task.name)
        let from = due.map { calendar.startOfDay(for: $0.date) }
        return ((try? context.fetch(descriptor)) ?? []).contains { copy in
            guard RepeatDuplicates.matchName(copy.name) == name, copy.repeatRule == rule else { return false }
            guard let from, let copyDue = copy.dueDate else { return true }
            return copyDue >= from
        }
    }

    /// Undoes a completion, removing the next occurrence it created.
    func uncomplete(_ task: TaskItem, now: Date = .now) {
        guard task.isCompleted else { return }
        task.completedAt = nil
        task.touch(now)
        log?.cancel(task)
        let id = task.id
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.previousOccurrenceID == id })
        for spawned in (try? context.fetch(descriptor)) ?? [] where !spawned.isCompleted {
            context.delete(spawned)
        }
    }

    /// Undoes a postpone: puts the due date back and takes one off the count.
    func unpostpone(_ task: TaskItem, to due: DueDate?, now: Date = .now) {
        task.due = due
        task.postponeCount = max(0, task.postponeCount - 1)
        task.touch(now)
    }

    /// Moves a task on by one day without changing its repeat rule. An overdue task moves to tomorrow.
    func postpone(_ task: TaskItem, now: Date = .now) {
        task.due = RepeatScheduler(calendar: calendar).postponed(task.due, now: now)
        task.postponeCount += 1
        task.touch(now)
    }

    /// Adds a task from a Smart Add line. Tags that don't exist yet are created (grey).
    /// With `dueTodayIfNone`, a line with no due date is due today (the + sheet does this).
    @discardableResult
    func add(line: String, now: Date = .now, dueTodayIfNone: Bool = false) -> TaskItem? {
        let parsed = SmartAddParser(calendar: calendar, now: now).parse(line)
        let name = parsed.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let task = TaskItem(name: name)
        task.due = parsed.due ?? (dueTodayIfNone ? DueDate(date: calendar.startOfDay(for: now), hasTime: false) : nil)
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

    // MARK: - Checklist and notes

    /// Adds a checklist line; blank text is ignored.
    func addChecklistItem(_ text: String, to task: TaskItem, now: Date = .now) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        task.checklist.append(ChecklistItem(text: trimmed))
        task.touch(now)
    }

    func toggleChecklistItem(_ id: UUID, in task: TaskItem, now: Date = .now) {
        var items = task.checklist
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].done.toggle()
        task.checklist = items
        task.touch(now)
    }

    func renameChecklistItem(_ id: UUID, to text: String, in task: TaskItem, now: Date = .now) {
        var items = task.checklist
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            items.remove(at: index)
        } else {
            items[index].text = trimmed
        }
        task.checklist = items
        task.touch(now)
    }

    func removeChecklistItems(_ ids: Set<UUID>, from task: TaskItem, now: Date = .now) {
        task.checklist = task.checklist.filter { !ids.contains($0.id) }
        task.touch(now)
    }

    /// Adds a note; blank text is ignored.
    @discardableResult
    func addNote(_ body: String, to task: TaskItem, now: Date = .now) -> Note? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let note = Note(body: trimmed, createdAt: now)
        context.insert(note)
        note.task = task
        task.touch(now)
        return note
    }

    func deleteNote(_ note: Note, now: Date = .now) {
        note.task?.touch(now)
        context.delete(note)
    }

    // MARK: - Tags

    enum TagError: Error, Equatable {
        case invalid
        case taken
    }

    /// Renames a tag. The name follows Smart Add's rules and must not belong to another tag.
    func rename(_ tag: Tag, to raw: String) throws(TagError) {
        guard let name = TagName.normalised(raw) else { throw .invalid }
        guard name != tag.name else { return }
        let descriptor = FetchDescriptor<Tag>(predicate: #Predicate { $0.name == name })
        if let existing = try? context.fetch(descriptor), !existing.isEmpty { throw .taken }
        tag.name = name
        for task in tag.tasks ?? [] { task.touch() }
    }

    /// Removes a tag from every task and deletes it. The tasks stay.
    /// Makes a new tag from the Tags screen. The name follows Smart Add's rules and must be new.
    @discardableResult
    func createTag(named raw: String) throws(TagError) -> Tag {
        guard let name = TagName.normalised(raw) else { throw .invalid }
        let descriptor = FetchDescriptor<Tag>(predicate: #Predicate { $0.name == name })
        if let existing = try? context.fetch(descriptor), !existing.isEmpty { throw .taken }
        let tag = Tag(name: name)
        context.insert(tag)
        return tag
    }

    func delete(_ tag: Tag) {
        for task in tag.tasks ?? [] {
            task.tags?.removeAll { $0.id == tag.id }
            task.touch()
        }
        context.delete(tag)
    }

    func add(_ tag: Tag, to task: TaskItem) {
        guard !(task.tags ?? []).contains(where: { $0.id == tag.id }) else { return }
        task.tags = (task.tags ?? []) + [tag]
        task.touch()
    }

    func remove(_ tag: Tag, from task: TaskItem) {
        task.tags?.removeAll { $0.id == tag.id }
        task.touch()
    }

    // MARK: - Smart lists

    enum SmartListError: Error, Equatable {
        case noName
        case badQuery(String)
    }

    /// Checks a smart list's name and query; returns the cleaned name.
    func checkSmartList(name: String, query: String, now: Date = .now) throws(SmartListError) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .noName }
        do {
            _ = try QueryParser(calendar: calendar, now: now).parse(query)
        } catch let error as QueryError {
            throw .badQuery(error.message)
        } catch {
            throw .badQuery("That query can't be read.")
        }
        return trimmed
    }

    /// Saves a new smart list at the end of the sidebar.
    @discardableResult
    func addSmartList(name: String, query: String, now: Date = .now) throws(SmartListError) -> SmartList {
        let cleaned = try checkSmartList(name: name, query: query, now: now)
        let existing = (try? context.fetch(FetchDescriptor<SmartList>())) ?? []
        let list = SmartList(name: cleaned, query: query.trimmingCharacters(in: .whitespacesAndNewlines),
                             sortOrder: (existing.map(\.sortOrder).max() ?? -1) + 1)
        context.insert(list)
        return list
    }

    func update(_ list: SmartList, name: String, query: String, now: Date = .now) throws(SmartListError) {
        list.name = try checkSmartList(name: name, query: query, now: now)
        list.query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func delete(_ list: SmartList) {
        context.delete(list)
    }

    // MARK: - Inbox

    /// Moves a task Claude added into my tasks.
    func confirm(_ task: TaskItem, now: Date = .now) {
        task.inInbox = false
        task.touch(now)
    }

    func confirmAll(_ tasks: [TaskItem], now: Date = .now) {
        for task in tasks where task.inInbox { confirm(task, now: now) }
    }
}
