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

@MainActor
struct RepeatDuplicatesTests {
    let container = Store.inMemory()
    var context: ModelContext { container.mainContext }
    var actions: TaskActions { TaskActions(context: context, calendar: Fixtures.calendar) }

    private func open() throws -> [TaskItem] {
        try context.fetch(FetchDescriptor<TaskItem>()).filter { !$0.isCompleted }
    }

    /// Like the RTM export: three open copies of one weekly task, one already done this week.
    @Test func keepingOneCopyMergesTheOthers() throws {
        let a = try #require(actions.add(line: "Discuss Finances ^19 dec #claire *every week", now: Fixtures.now))
        let b = try #require(actions.add(line: "Discuss finances ^26 dec *every week", now: Fixtures.now))
        let c = try #require(actions.add(line: "Discuss Finances ^26 dec *every week", now: Fixtures.now))
        actions.addNote("Pension letter", to: c, now: Fixtures.now)
        _ = try #require(actions.add(line: "Discuss Finances ^26 dec *every month", now: Fixtures.now))  // another rule: not a copy
        _ = try #require(actions.add(line: "Water plants ^today *every week", now: Fixtures.now))
        try context.save()

        let finder = RepeatDuplicates(context: context)
        let groups = finder.groups()
        #expect(groups.count == 1)
        let group = try #require(groups.first)
        #expect(group.copies.first?.id == a.id)
        #expect(Set(group.copies.map(\.id)) == [a.id, b.id, c.id])

        try finder.keep(b, from: group, now: Fixtures.now)
        #expect(finder.groups().isEmpty)
        #expect(try open().count == 3)
        #expect(b.notes?.map(\.body) == ["Pension letter"])
        #expect(b.tags?.map(\.name) == ["claire"])
    }

    @Test func completingDoesNotAddACopyThatIsAlreadyThere() throws {
        // Two separate "after" tasks, both completed: the second finds the first's next copy.
        let first = try #require(actions.add(line: "Nizerol ^17 dec 2026 *after 4 days", now: Fixtures.now))
        let second = try #require(actions.add(line: "Nizerol ^7 oct 2026 *after 4 days", now: Fixtures.now))
        #expect(actions.complete(first, now: Fixtures.now) != nil)
        #expect(actions.complete(second, now: Fixtures.now) == nil)
        #expect(try open().count == 1)

        // A weekly task whose next copy already exists from RTM.
        let now = try #require(actions.add(line: "Weekly financial review ^19 dec *every week", now: Fixtures.now))
        _ = try #require(actions.add(line: "Weekly financial review ^26 dec *every week", now: Fixtures.now))
        #expect(actions.complete(now, now: Fixtures.now) == nil)
        #expect(try open().filter { $0.name == "Weekly financial review" }.count == 1)

        // An older copy that's still open doesn't stop the next one being made.
        let stale = try #require(actions.add(line: "Charge laptop ^5 dec 2026 *every sat", now: Fixtures.now))
        let current = try #require(actions.add(line: "Charge laptop ^19 dec *every sat", now: Fixtures.now))
        #expect(actions.complete(current, now: Fixtures.now) != nil)
        #expect(!stale.isCompleted)
    }
}

struct QuickPickTests {
    let calendar = Fixtures.calendar
    let now = Fixtures.now

    private func parse(_ line: String) -> SmartAddResult {
        SmartAddParser(calendar: calendar, now: now).parse(line)
    }

    @Test func everyChoiceIsReadBySmartAdd() {
        for choice in QuickPick.dueChoices(calendar: calendar, now: now) {
            #expect(parse("Buy stamps \(choice.token)").due != nil, "\(choice.token)")
        }
        for choice in QuickPick.repeatChoices {
            #expect(parse("Water plants \(choice.token)").repeatRule != nil, "\(choice.token)")
        }
        // Sat 19 Dec: the weekdays offered start on Monday.
        #expect(QuickPick.dueChoices(calendar: calendar, now: now)[2].token == "^mon")
    }

    @Test func pickingReplacesWhatWasThere() {
        var line = "Buy dog food ^fri !3 #home"
        line = QuickPick.set(.priority, to: "!1", in: line, calendar: calendar, now: now)
        #expect(parse(line).priority == 1)
        line = QuickPick.set(.due, to: "^tomorrow", in: line, calendar: calendar, now: now)
        #expect(parse(line).due == Fixtures.day(2026, 12, 20))
        line = QuickPick.set(.tag("shopping"), to: "#shopping", in: line, calendar: calendar, now: now)
        line = QuickPick.set(.tag("shopping"), to: "#shopping", in: line, calendar: calendar, now: now)
        #expect(parse(line).tags == ["home", "shopping"])
        line = QuickPick.set(.priority, to: nil, in: line, calendar: calendar, now: now)
        #expect(parse(line).priority == 0)
        #expect(parse(line).name == "Buy dog food")
    }
}

@MainActor
struct AddDefaultsTests {
    let container = Store.inMemory()
    var actions: TaskActions { TaskActions(context: container.mainContext, calendar: Fixtures.calendar) }

    @Test func plusSheetTasksAreDueTodayUnlessDated() throws {
        let plain = try #require(actions.add(line: "Buy stamps", now: Fixtures.now, dueTodayIfNone: true))
        #expect(plain.due == Fixtures.day(2026, 12, 19))
        let dated = try #require(actions.add(line: "Buy stamps ^mon", now: Fixtures.now, dueTodayIfNone: true))
        #expect(dated.due == Fixtures.day(2026, 12, 21))
        let undated = try #require(actions.add(line: "Someday idea", now: Fixtures.now))
        #expect(undated.due == nil)
    }

    @Test func tagsCanBeMadeOnTheirOwn() throws {
        let tag = try actions.createTag(named: "#Garden")
        #expect(tag.name == "garden")
        #expect(throws: TaskActions.TagError.taken) { try actions.createTag(named: "garden") }
        #expect(throws: TaskActions.TagError.invalid) { try actions.createTag(named: "two words") }
    }
}
