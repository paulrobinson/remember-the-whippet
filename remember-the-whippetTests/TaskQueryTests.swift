import Foundation
import Testing
@testable import remember_the_whippet

struct TaskQueryTests {
    let parser = QueryParser(calendar: Fixtures.calendar, now: Fixtures.now)
    let evaluator = QueryEvaluator(calendar: Fixtures.calendar, now: Fixtures.now)

    private func names(_ query: String) throws -> Set<String> {
        let parsed = try parser.parse(query)
        return Set(evaluator.filter(Fixtures.allTasks, parsed).map(\.name))
    }

    @Test func builtInViews() throws {
        #expect(try names(BuiltInView.dueToday.query) == ["Book car service", "Renew car tax", "Order printer ink"])
        #expect(try names(BuiltInView.dueTomorrow.query) == ["Buy dog food"])
        #expect(try names(BuiltInView.dueThisWeek.query) == ["Book car service", "Renew car tax", "Order printer ink", "Buy dog food", "Pay window cleaner"])
        #expect(try names(BuiltInView.allTasks.query).count == 7)
    }

    @Test func emptyQueryShowsEveryOpenTask() throws {
        #expect(try names("").count == 7)
        #expect(try !names("").contains("Water the plants"))
    }

    @Test func completedOnlyAppearsWhenAskedFor() throws {
        #expect(try names("completed") == ["Water the plants"])
        #expect(try names("completed AND due:\"last week\"") == ["Water the plants"])
    }

    @Test func tagsAndPriorities() throws {
        #expect(try names("tag:home") == ["Pay window cleaner", "Fix shed door"])
        #expect(try names("tag:home OR priority:1") == ["Pay window cleaner", "Fix shed door", "Book car service"])
        #expect(try names("priority:1 NOT completed") == ["Book car service"])
        #expect(try names("priority:none") == ["Buy dog food", "Fix shed door"])
        #expect(try names("tag:none") == ["Book car service", "Renew car tax", "Order printer ink", "Book holiday"])
    }

    @Test func dueFilters() throws {
        #expect(try names("due:none") == ["Fix shed door"])
        #expect(try names("due:yesterday") == ["Order printer ink"])
        #expect(try names("overdue") == ["Order printer ink"])
        #expect(try names("due:\"25 dec\"") == ["Pay window cleaner"])
    }

    @Test func freeTextSearchesNamesAndNotes() throws {
        #expect(try names("\"window cleaner\"") == ["Pay window cleaner"])
        #expect(try names("transfer") == ["Pay window cleaner"])
        #expect(try names("car") == ["Book car service", "Renew car tax"])
        #expect(try names("car tax") == ["Renew car tax"])
    }

    @Test func hasAndRepeating() throws {
        #expect(try names("has:notes") == ["Pay window cleaner"])
        #expect(try names("has:checklist") == ["Pay window cleaner"])
        #expect(try names("repeating") == ["Pay window cleaner"])
    }

    @Test func bracketsAndPrecedence() throws {
        #expect(try names("(tag:home OR tag:shopping) AND due:\"this week\"") == ["Buy dog food", "Pay window cleaner"])
        #expect(try names("NOT tag:home AND priority:2") == ["Book holiday"])
    }

    @Test func badQueriesExplainTheProblem() {
        #expect(throws: QueryError.self) { try parser.parse("(tag:home") }
        #expect(throws: QueryError.self) { try parser.parse("tag:home)") }
        #expect(throws: QueryError.self) { try parser.parse("priority:7") }
        #expect(throws: QueryError.self) { try parser.parse("due:someday") }
        #expect(throws: QueryError.self) { try parser.parse("tag:home OR") }
        #expect(throws: QueryError.self) { try parser.parse("\"unclosed") }
    }
}

struct TaskOrderingTests {
    @Test func dueTodayOrder() {
        // Priority first; within priority 3, today's task sits above yesterday's.
        let sorted = TaskSorter().sorted([Fixtures.orderPrinterInk, Fixtures.renewCarTax, Fixtures.bookCarService])
        #expect(sorted.map(\.name) == ["Book car service", "Renew car tax", "Order printer ink"])
    }

    @Test func noDueDateComesLastThenName() {
        let a = TaskSnapshot(name: "Alpha")
        let b = TaskSnapshot(name: "Beta", due: Fixtures.day(2026, 12, 1))
        let c = TaskSnapshot(name: "Charlie")
        let sorted = TaskSorter().sorted([c, a, b])
        #expect(sorted.map(\.name) == ["Beta", "Alpha", "Charlie"])
    }

    @Test func dueThisWeekGroupsByDay() throws {
        let parser = QueryParser(calendar: Fixtures.calendar, now: Fixtures.now)
        let evaluator = QueryEvaluator(calendar: Fixtures.calendar, now: Fixtures.now)
        let tasks = evaluator.filter(Fixtures.allTasks, try parser.parse(BuiltInView.dueThisWeek.query))
        let groups = DayGrouper(calendar: Fixtures.calendar, now: Fixtures.now).groups(tasks)

        // Overdue tasks sit in Today's section: a past due date isn't treated as late.
        #expect(groups.map(\.kind) == [
            .day(Fixtures.date(2026, 12, 19)),
            .day(Fixtures.date(2026, 12, 20)),
            .day(Fixtures.date(2026, 12, 25)),
        ])
        #expect(groups[0].tasks.map(\.name) == ["Book car service", "Renew car tax", "Order printer ink"])

        let separate = DayGrouper(calendar: Fixtures.calendar, now: Fixtures.now, mergeOverdueIntoToday: false).groups(tasks)
        #expect(separate.first?.kind == .overdue)
    }

    @Test func doneTodayCountsTodaysAndOlderTasksOnly() {
        let done = [
            TaskSnapshot(name: "Due today, done today", due: Fixtures.day(2026, 12, 19), completedAt: Fixtures.date(2026, 12, 19, 8)),
            TaskSnapshot(name: "Overdue, done today", due: Fixtures.day(2026, 12, 15), completedAt: Fixtures.date(2026, 12, 19, 9)),
            TaskSnapshot(name: "Done early", due: Fixtures.day(2026, 12, 23), completedAt: Fixtures.date(2026, 12, 19, 9)),
            TaskSnapshot(name: "Done yesterday", due: Fixtures.day(2026, 12, 18), completedAt: Fixtures.date(2026, 12, 18, 20)),
            TaskSnapshot(name: "Still open", due: Fixtures.day(2026, 12, 19)),
        ]
        #expect(doneTodayCount(done, calendar: Fixtures.calendar, now: Fixtures.now) == 2)
    }

    @Test func badgeCountsTodayAndOverdue() {
        #expect(badgeCount(Fixtures.allTasks, calendar: Fixtures.calendar, now: Fixtures.now) == 3)
    }

    @Test func checklistProgress() {
        #expect(Fixtures.payWindowCleaner.checklistProgress == "1/2")
        #expect(Fixtures.fixShedDoor.checklistProgress == nil)
    }
}
