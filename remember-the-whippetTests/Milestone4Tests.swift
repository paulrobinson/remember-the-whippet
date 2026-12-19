import Foundation
import SwiftData
import Testing
@testable import remember_the_whippet

struct CompletionLogTests {
    let calendar = Fixtures.calendar

    private func entry(_ name: String, completed: Date, ready: Date? = nil, id: UUID = UUID()) -> CompletionLogEntry {
        CompletionLogEntry(taskID: id, completedAt: completed, name: name,
                           dueDate: Fixtures.date(2026, 12, 15), dueHasTime: false, priority: 1,
                           tags: ["home", "money"], repeatSummary: "Every month",
                           readyAt: ready ?? completed.addingTimeInterval(CompletionLogQueue.undoWindow))
    }

    @Test func csvLine() {
        let row = entry("Pay window cleaner", completed: Fixtures.date(2026, 12, 15, 13, 42))
        #expect(CompletionLogCSV.line(row, calendar: calendar)
                == "2026-12-15 13:42,Pay window cleaner,2026-12-15,1,home money,Every month")
        #expect(CompletionLogCSV.fileName(year: 2026) == "Completed 2026.csv")
    }

    @Test func csvEscapesCommasAndQuotes() {
        #expect(CompletionLogCSV.escape("Milk, eggs") == "\"Milk, eggs\"")
        #expect(CompletionLogCSV.escape("Say \"hi\"") == "\"Say \"\"hi\"\"\"")
        #expect(CompletionLogCSV.escape("plain") == "plain")
    }

    @Test func undoKeepsARowOutOfTheLog() {
        let now = Fixtures.now
        var queue = CompletionLogQueue()
        let id = UUID()
        queue.add(entry("Buy dog food", completed: now, id: id))
        queue.add(entry("Fix shed door", completed: now))
        #expect(queue.ready(at: now).isEmpty)
        queue.cancel(taskID: id)
        let later = now.addingTimeInterval(CompletionLogQueue.undoWindow + 1)
        #expect(queue.ready(at: later).map(\.name) == ["Fix shed door"])
        queue.remove(queue.ready(at: later))
        #expect(queue.entries.isEmpty)
    }

    @Test func appendsByYearWithOneHeader() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try CompletionLogCSV.append([entry("First", completed: Fixtures.date(2026, 12, 30, 9))], to: folder, calendar: calendar)
        try CompletionLogCSV.append([entry("Second", completed: Fixtures.date(2026, 12, 31, 9)),
                                     entry("New year", completed: Fixtures.date(2027, 1, 1, 9))], to: folder, calendar: calendar)

        let y2026 = try String(contentsOf: folder.appendingPathComponent("Completed 2026.csv"), encoding: .utf8)
        let lines2026 = y2026.split(separator: "\n").map(String.init)
        #expect(lines2026.count == 3)
        #expect(lines2026.first == CompletionLogCSV.header)
        #expect(lines2026[1].contains("First"))
        #expect(lines2026[2].contains("Second"))

        let y2027 = try String(contentsOf: folder.appendingPathComponent("Completed 2027.csv"), encoding: .utf8)
        #expect(y2027.split(separator: "\n").count == 2)
    }

    @MainActor
    @Test func nothingIsLoggedBeforeAFolderIsChosen() throws {
        let defaults = try #require(UserDefaults(suiteName: "rtw-tests-\(UUID().uuidString)"))
        let logger = CompletionLogger(defaults: defaults, calendar: calendar)
        let container = Store.inMemory()
        let actions = TaskActions(context: container.mainContext, calendar: calendar, log: logger)
        let task = try #require(actions.add(line: "Buy dog food", now: Fixtures.now))
        actions.complete(task, now: Fixtures.now)
        #expect(!logger.isOn)
        #expect(logger.waiting == 0)
    }
}

@MainActor
struct SmartListTests {
    let container = Store.inMemory()
    var context: ModelContext { container.mainContext }
    var actions: TaskActions { TaskActions(context: context, calendar: Fixtures.calendar) }

    @Test func savingFromSearch() throws {
        let first = try actions.addSmartList(name: "  Top priority ", query: "priority:1", now: Fixtures.now)
        let second = try actions.addSmartList(name: "Home or urgent", query: "tag:home OR priority:1", now: Fixtures.now)
        #expect(first.name == "Top priority")
        #expect(second.sortOrder == first.sortOrder + 1)
    }

    @Test func refusesBadInput() {
        #expect(throws: TaskActions.SmartListError.noName) {
            try actions.addSmartList(name: " ", query: "priority:1", now: Fixtures.now)
        }
        #expect(throws: TaskActions.SmartListError.badQuery("A quote is missing its closing \".")) {
            try actions.addSmartList(name: "Broken", query: "due:\"this week", now: Fixtures.now)
        }
    }

    @Test func editingAndDeleting() throws {
        let list = try actions.addSmartList(name: "No due date", query: "due:none", now: Fixtures.now)
        try actions.update(list, name: "Someday", query: "due:none AND NOT tag:work", now: Fixtures.now)
        #expect(list.name == "Someday")
        #expect(list.query == "due:none AND NOT tag:work")
        actions.delete(list)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<SmartList>()).isEmpty)
    }
}

/// Repeats through the whole flow: added with Smart Add, completed, shown in the right views.
@MainActor
struct RepeatsEndToEndTests {
    let container = Store.inMemory()
    var context: ModelContext { container.mainContext }
    var actions: TaskActions { TaskActions(context: context, calendar: Fixtures.calendar) }

    private func open() throws -> [TaskItem] {
        try context.fetch(FetchDescriptor<TaskItem>()).filter { !$0.isCompleted }
    }

    private func names(in view: BuiltInView, now: Date) throws -> [String] {
        let query = try QueryParser(calendar: Fixtures.calendar, now: now).parse(view.query)
        let all = try context.fetch(FetchDescriptor<TaskItem>()).map(\.snapshot)
        return QueryEvaluator(calendar: Fixtures.calendar, now: now).filter(all, query).map(\.name)
    }

    @Test func weeklyTaskMovesThroughTheViews() throws {
        // Sat 19 Dec: "every mon" first falls on Mon 21 Dec.
        let task = try #require(actions.add(line: "Put the bins out ^mon *every mon", now: Fixtures.now))
        #expect(task.due == Fixtures.day(2026, 12, 21))
        #expect(try names(in: .dueThisWeek, now: Fixtures.now) == ["Put the bins out"])
        #expect(try names(in: .dueToday, now: Fixtures.now).isEmpty)

        // Done on the Monday: the next one is the following Monday and shows in All tasks.
        let monday = Fixtures.date(2026, 12, 21, 8)
        let next = try #require(actions.complete(task, now: monday))
        #expect(next.due == Fixtures.day(2026, 12, 28))
        #expect(try names(in: .dueToday, now: monday).isEmpty)
        #expect(try names(in: .allTasks, now: monday) == ["Put the bins out"])
        #expect(try open().count == 1)
    }

    @Test func missedEveryTaskCatchesUpOneDateAtATime() throws {
        let task = try #require(actions.add(line: "Water the plants ^14 dec *every 2 days", now: Fixtures.date(2026, 12, 13)))
        // Overdue on the 19th: it shows in Due today.
        #expect(try names(in: .dueToday, now: Fixtures.now) == ["Water the plants"])
        let next = try #require(actions.complete(task, now: Fixtures.now))
        #expect(next.due == Fixtures.day(2026, 12, 16))
        // Still overdue, so it stays in Due today until caught up.
        #expect(try names(in: .dueToday, now: Fixtures.now) == ["Water the plants"])
    }

    @Test func afterTaskCountsFromCompletion() throws {
        let task = try #require(actions.add(line: "Clean HR strap ^today *after 2 weeks", now: Fixtures.now))
        let next = try #require(actions.complete(task, now: Fixtures.date(2026, 12, 22, 18)))
        #expect(next.due == Fixtures.day(2027, 1, 5))
        #expect(next.repeatRule == RepeatRule(kind: .after, frequency: .weekly, interval: 2))
    }

    @Test func postponingKeepsTheRule() throws {
        let task = try #require(actions.add(line: "Book holiday ^today *every year", now: Fixtures.now))
        actions.postpone(task, now: Fixtures.now)
        #expect(task.due == Fixtures.day(2026, 12, 20))
        #expect(task.repeatRule == RepeatRule(kind: .every, frequency: .yearly))
        let next = try #require(actions.complete(task, now: Fixtures.date(2026, 12, 20, 9)))
        #expect(next.due == Fixtures.day(2027, 12, 20))
    }

    @Test func undoRemovesTheNextOneAndTheLogRow() throws {
        let task = try #require(actions.add(line: "Pay window cleaner ^today *every month", now: Fixtures.now))
        actions.complete(task, now: Fixtures.now)
        #expect(try open().count == 1)
        actions.uncomplete(task, now: Fixtures.now)
        #expect(try open().map(\.id) == [task.id])
    }
}
