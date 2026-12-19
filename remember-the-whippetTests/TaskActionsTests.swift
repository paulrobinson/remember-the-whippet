import Foundation
import SwiftData
import Testing
@testable import remember_the_whippet

@MainActor
struct TaskActionsTests {
    let container = Store.inMemory()
    var context: ModelContext { container.mainContext }
    var actions: TaskActions { TaskActions(context: context, calendar: Fixtures.calendar) }

    private func allTasks() throws -> [TaskItem] {
        try context.fetch(FetchDescriptor<TaskItem>())
    }

    @Test func addReadsSmartAddAndReusesTags() throws {
        let first = try #require(actions.add(line: "Pay window cleaner ^fri !2 #home #money *every month", now: Fixtures.now))
        #expect(first.name == "Pay window cleaner")
        #expect(first.due == Fixtures.day(2026, 12, 25))
        #expect(first.priority == 2)
        #expect(first.repeatRule == RepeatRule(kind: .every, frequency: .monthly))
        #expect(first.sortedTags.map(\.name) == ["home", "money"])

        _ = actions.add(line: "Fix shed door #home", now: Fixtures.now)
        #expect(try context.fetch(FetchDescriptor<remember_the_whippet.Tag>()).count == 2)
    }

    @Test func addIgnoresAnEmptyName() {
        #expect(actions.add(line: "^today !1", now: Fixtures.now) == nil)
    }

    @Test func completingARepeatingTaskCreatesTheNextOne() throws {
        let task = try #require(actions.add(line: "Pay window cleaner ^25 dec !2 #home *every month", now: Fixtures.now))
        task.checklist = [ChecklistItem(text: "Check invoice", done: true), ChecklistItem(text: "Pay")]
        let note = Note(body: "Bank transfer")
        context.insert(note)
        note.task = task

        let next = try #require(actions.complete(task, now: Fixtures.date(2026, 12, 26, 9)))
        #expect(task.completedAt == Fixtures.date(2026, 12, 26, 9))
        #expect(next.due == Fixtures.day(2027, 1, 25))
        #expect(next.priority == 2)
        #expect(next.sortedTags.map(\.name) == ["home"])
        #expect(next.checklist.map(\.text) == ["Check invoice", "Pay"])
        #expect(next.checklist.allSatisfy { !$0.done })
        #expect(next.sortedNotes.isEmpty)
        #expect(task.sortedNotes.map(\.body) == ["Bank transfer"])
        #expect(try allTasks().count == 2)
    }

    @Test func completingAPlainTaskCreatesNothing() throws {
        let task = try #require(actions.add(line: "Buy coffee ^today", now: Fixtures.now))
        #expect(actions.complete(task, now: Fixtures.now) == nil)
        #expect(task.isCompleted)
        #expect(try allTasks().count == 1)
    }

    @Test func undoingACompletionRemovesTheNextOccurrence() throws {
        let task = try #require(actions.add(line: "Water plants ^today *after 3 days", now: Fixtures.now))
        actions.complete(task, now: Fixtures.now)
        #expect(try allTasks().count == 2)
        actions.uncomplete(task)
        #expect(!task.isCompleted)
        #expect(try allTasks().count == 1)
    }

    @Test func postponeMovesOneDayAndCounts() throws {
        let task = try #require(actions.add(line: "Renew car tax ^today", now: Fixtures.now))
        actions.postpone(task, now: Fixtures.now)
        actions.postpone(task, now: Fixtures.now)
        #expect(task.due == Fixtures.day(2026, 12, 21))
        #expect(task.postponeCount == 2)
    }

    @Test func snapshotCarriesWhatQueriesNeed() throws {
        let task = try #require(actions.add(line: "Pay window cleaner ^25 dec !2 #money #home *monthly", now: Fixtures.now))
        task.checklist = [ChecklistItem(text: "A", done: true), ChecklistItem(text: "B")]
        let snapshot = task.snapshot
        #expect(snapshot.id == task.id)
        #expect(snapshot.tags == ["home", "money"])
        #expect(snapshot.isRepeating)
        #expect(snapshot.checklistProgress == "1/2")
    }
}

/// "Protecting my data": tasks written to a store on disk come back intact when it is reopened.
@MainActor
struct StorePersistenceTests {
    @Test func tasksSurviveReopeningTheStore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("tasks.store")

        do {
            let container = try Store.onDisk(at: url)
            let actions = TaskActions(context: container.mainContext, calendar: Fixtures.calendar)
            let task = try #require(actions.add(line: "Pay window cleaner ^25 dec 9am !2 #home *every last fri", now: Fixtures.now))
            task.checklist = [ChecklistItem(text: "Check invoice", done: true)]
            let note = Note(body: "Bank transfer")
            container.mainContext.insert(note)
            note.task = task
            actions.postpone(task, now: Fixtures.now)
            try container.mainContext.save()
        }

        let reopened = try Store.onDisk(at: url)
        let tasks = try reopened.mainContext.fetch(FetchDescriptor<TaskItem>())
        let task = try #require(tasks.first)
        #expect(tasks.count == 1)
        #expect(task.name == "Pay window cleaner")
        #expect(task.due == Fixtures.at(2026, 12, 26, 9))
        #expect(task.priority == 2)
        #expect(task.postponeCount == 1)
        #expect(task.repeatRule == RepeatRule(kind: .every, frequency: .monthly, weekdays: [.friday], setPosition: -1))
        #expect(task.checklist == [task.checklist[0]] && task.checklist.first?.text == "Check invoice")
        #expect(task.sortedTags.map(\.name) == ["home"])
        #expect(task.sortedNotes.map(\.body) == ["Bank transfer"])
    }
}

struct DueFormatterTests {
    let formatter = DueFormatter(calendar: Fixtures.calendar, now: Fixtures.now)

    @Test func labels() {
        #expect(formatter.label(Fixtures.day(2026, 12, 19)) == "Today")
        #expect(formatter.label(Fixtures.day(2026, 12, 20)) == "Tomorrow")
        #expect(formatter.label(Fixtures.day(2026, 12, 18)) == "Yesterday")
        #expect(formatter.label(Fixtures.day(2026, 12, 24)) == "Thu")
        #expect(formatter.label(Fixtures.day(2026, 12, 26)) == "26 Dec")
        #expect(formatter.label(Fixtures.day(2026, 12, 14)) == "14 Dec")
        #expect(formatter.label(Fixtures.day(2027, 1, 3)) == "3 Jan 2027")
        #expect(formatter.label(Fixtures.at(2026, 12, 19, 9, 30)) == "Today 09:30")
    }

    @Test func headings() {
        #expect(formatter.dayHeading(Fixtures.date(2026, 12, 19)) == "Today, Sat 19 Dec")
        #expect(formatter.dayHeading(Fixtures.date(2026, 12, 20)) == "Tomorrow, Sun 20 Dec")
        #expect(formatter.dayHeading(Fixtures.date(2026, 12, 23)) == "Wed 23 Dec")
    }

    @Test func overdue() {
        #expect(formatter.isOverdue(Fixtures.day(2026, 12, 18)))
        #expect(!formatter.isOverdue(Fixtures.at(2026, 12, 19, 8)))
    }
}
