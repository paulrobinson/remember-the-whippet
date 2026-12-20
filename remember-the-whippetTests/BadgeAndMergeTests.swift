import Foundation
import SwiftData
import Testing
@testable import remember_the_whippet

struct BadgePlanTests {
    @Test func countsNowAndAtEachComingMidnight() {
        let plan = BadgePlan(tasks: Fixtures.allTasks, calendar: Fixtures.calendar, now: Fixtures.now)
        // Sat 19 Dec: two due today plus the overdue printer ink.
        #expect(plan.now == 3)
        // Dog food joins on the 20th, the window cleaner on the 25th; nothing ever drops off.
        #expect(plan.rollovers.map(\.count) == [4, 4, 4, 4, 4, 5, 5])
        #expect(plan.rollovers.first?.at == Fixtures.date(2026, 12, 20))
        #expect(plan.rollovers.last?.at == Fixtures.date(2026, 12, 26))
    }

    @MainActor
    @Test func leavesOutInboxAndCompletedTasks() throws {
        let container = Store.inMemory()
        let actions = TaskActions(context: container.mainContext, calendar: Fixtures.calendar)
        _ = actions.add(line: "Book car service ^today", now: Fixtures.now)
        let inbox = try #require(actions.add(line: "Call the vet ^today", now: Fixtures.now))
        inbox.inInbox = true
        let done = try #require(actions.add(line: "Renew car tax ^today", now: Fixtures.now))
        actions.complete(done, now: Fixtures.now)
        let plan = BadgeKeeper(calendar: Fixtures.calendar).plan(container.mainContext, now: Fixtures.now)
        #expect(plan.now == 1)
    }
}

@MainActor
struct InboxAddedTimeTests {
    @Test func readsTheTimesTheSheetSends() {
        let calendar = Fixtures.calendar
        #expect(SheetSync.addedTime("2026-12-18 23:30", calendar: calendar) == Fixtures.date(2026, 12, 18, 23, 30))
        #expect(SheetSync.addedTime("2026-12-18T23:30:00Z", calendar: calendar) == Fixtures.date(2026, 12, 18, 23, 30))
        #expect(SheetSync.addedTime("2026-07-01T09:00:00+01:00", calendar: calendar) == Fixtures.date(2026, 7, 1, 9, 0))
        #expect(SheetSync.addedTime("", calendar: calendar) == nil)
        #expect(SheetSync.addedTime("soon", calendar: calendar) == nil)
        #expect(SheetSync.addedTime(nil, calendar: calendar) == nil)
    }

    @Test func datesCountFromWhenClaudeAddedTheRow() async throws {
        let container = Store.inMemory()
        let fake = FakeSheet()
        let defaults = try #require(UserDefaults(suiteName: "rtw-added-tests-\(UUID().uuidString)"))
        let sync = SheetSync(defaults: defaults, calendar: Fixtures.calendar, keyAccount: "test", transport: fake)
        sync.attach(container.mainContext)
        // Added late on Friday, collected on Saturday morning.
        fake.inboxRows = [["id": "a", "line": "Put the bins out ^tomorrow", "added": "2026-12-18 23:30"],
                          ["id": "b", "line": "Book the dentist", "added": "2026-12-18 23:31"],
                          ["id": "c", "line": "Buy stamps ^tomorrow"],
                          ["id": "d", "line": "Ring Mum ^tomorrow", "added": "2027-01-05 09:00"]]
        #expect(await sync.collectInbox(now: Fixtures.now) == 4)

        let tasks = try container.mainContext.fetch(FetchDescriptor<TaskItem>())
        func due(_ id: String) -> DueDate? { tasks.first { $0.inboxRowID == id }?.due }
        #expect(due("a") == Fixtures.day(2026, 12, 19))
        #expect(due("b") == Fixtures.day(2026, 12, 18))
        // No Added time (an older script): counts from collection, as before.
        #expect(due("c") == Fixtures.day(2026, 12, 20))
        // A time in the future can't be right, so collection time is used.
        #expect(due("d") == Fixtures.day(2026, 12, 20))
    }
}

@MainActor
struct DuplicateMergerTests {
    let container = Store.inMemory()
    var context: ModelContext { container.mainContext }
    var actions: TaskActions { TaskActions(context: context, calendar: Fixtures.calendar) }

    private func fetch<T: PersistentModel>(_ type: T.Type) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }

    @Test func nothingToMergeChangesNothing() throws {
        _ = actions.add(line: "Fix shed door #home", now: Fixtures.now)
        _ = actions.add(line: "Fix shed door #home", now: Fixtures.now)  // same name, different task: kept
        try context.save()
        #expect(try DuplicateMerger(context: context).run().total == 0)
        #expect(try fetch(TaskItem.self).count == 2)
    }

    @Test func tagsWithTheSameNameBecomeOne() throws {
        let a = Tag(name: "home")
        let b = Tag(name: "home", colourName: "green", emoji: "🏠")
        context.insert(a)
        context.insert(b)
        let shed = TaskItem(name: "Fix shed door")
        let bins = TaskItem(name: "Put the bins out")
        context.insert(shed)
        context.insert(bins)
        shed.tags = [a]
        bins.tags = [b, a]
        try context.save()

        let result = try DuplicateMerger(context: context).run()
        #expect(result.tags == 1)
        let tags = try fetch(Tag.self)
        #expect(tags.count == 1)
        let kept = try #require(tags.first)
        #expect(kept.colourName == "green")
        #expect(kept.emoji == "🏠")
        #expect(shed.tags?.map(\.name) == ["home"])
        #expect(bins.tags?.count == 1)
    }

    @Test func copiesOfOneTaskKeepTheNewestWithEveryNoteAndTag() throws {
        let old = TaskItem(name: "Pay window cleaner")
        let new = TaskItem(name: "Pay window cleaner (renamed)")
        new.id = old.id
        old.modifiedAt = Fixtures.date(2026, 12, 18)
        new.modifiedAt = Fixtures.now
        context.insert(old)
        context.insert(new)
        let note = Note(body: "Bank transfer")
        context.insert(note)
        note.task = old
        let money = Tag(name: "money")
        context.insert(money)
        old.tags = [money]
        try context.save()

        #expect(try DuplicateMerger(context: context).run().tasks == 1)
        let tasks = try fetch(TaskItem.self)
        #expect(tasks.count == 1)
        let kept = try #require(tasks.first)
        #expect(kept.name == "Pay window cleaner (renamed)")
        #expect(kept.notes?.map(\.body) == ["Bank transfer"])
        #expect(kept.tags?.map(\.name) == ["money"])
    }

    @Test func twoNextOccurrencesBecomeOne() throws {
        let task = try #require(actions.add(line: "Weekly financial review ^today *every week", now: Fixtures.now))
        actions.addChecklistItem("Check card", to: task)
        // Completed on the phone and the Mac before they synced: two next occurrences.
        let first = try #require(actions.complete(task, now: Fixtures.now))
        let second = TaskItem(name: first.name)
        second.previousOccurrenceID = task.id
        second.due = first.due
        second.repeatRule = first.repeatRule
        second.checklist = [ChecklistItem(text: "Check card", done: true)]
        second.createdAt = Fixtures.now.addingTimeInterval(5)
        context.insert(second)
        try context.save()

        #expect(try DuplicateMerger(context: context).run().tasks == 1)
        let open = try fetch(TaskItem.self).filter { !$0.isCompleted }
        #expect(open.count == 1)
        #expect(open.first?.id == first.id)
        #expect(open.first?.checklist.first?.done == true)
    }

    @Test func smartListsWithTheSameNameAndQueryBecomeOne() throws {
        context.insert(SmartList(name: "Top priority", query: "priority:1", sortOrder: 0))
        context.insert(SmartList(name: "Top priority", query: "priority:1", sortOrder: 0))
        context.insert(SmartList(name: "No due date", query: "due:none", sortOrder: 1))
        try context.save()
        #expect(try DuplicateMerger(context: context).run().smartLists == 1)
        #expect(try fetch(SmartList.self).map(\.name).sorted() == ["No due date", "Top priority"])
    }
}
