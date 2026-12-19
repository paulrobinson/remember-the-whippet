import Foundation
import SwiftData
import Testing
@testable import remember_the_whippet

struct SmartAddChipTests {
    let parser = SmartAddParser(calendar: Fixtures.calendar, now: Fixtures.now)

    private func chips(_ line: String) -> [SmartAddChip] {
        SmartAddEditing.chips(for: parser.parse(line), calendar: Fixtures.calendar, now: Fixtures.now)
    }

    @Test func specExampleChips() {
        // Today is Sat 19 Dec 2026, so ^fri is Fri 25 Dec.
        let result = chips("Pay window cleaner ^fri !2 #home *every month")
        #expect(result.map(\.text) == ["Due Fri 25 Dec", "Priority 2", "home", "Every month"])
        #expect(result.map(\.kind) == [.due, .priority, .tag("home"), .repeatRule])
    }

    @Test func dueTextShowsTimeAndOtherYears() {
        #expect(chips("Call ^mon 9am").first?.text == "Due Mon 21 Dec 09:00")
        #expect(chips("Renew passport ^3 jan").first?.text == "Due Sun 3 Jan 2027")
    }

    @Test func tappingAChipTakesItOut() {
        let line = "Pay window cleaner ^fri !2 #home *every month"
        let all = chips(line)
        #expect(SmartAddEditing.removing(all[0], from: line) == "Pay window cleaner !2 #home *every month")
        #expect(SmartAddEditing.removing(all[1], from: line) == "Pay window cleaner ^fri #home *every month")
        #expect(SmartAddEditing.removing(all[2], from: line) == "Pay window cleaner ^fri !2 *every month")
        #expect(SmartAddEditing.removing(all[3], from: line) == "Pay window cleaner ^fri !2 #home")
    }

    @Test func removingKeepsTheNameAndTrailingSpace() {
        let line = "Buy #home stuff #Home "
        let tag = chips(line).first { $0.kind == .tag("home") }!
        #expect(SmartAddEditing.removing(tag, from: line) == "Buy stuff ")
    }

    @Test func repeatedPriorityGoesCompletely() {
        let line = "Thing !1 !3"
        let priority = chips(line).first { $0.kind == .priority }!
        #expect(priority.text == "Priority 3")
        #expect(SmartAddEditing.removing(priority, from: line) == "Thing")
    }

    @Test func tagNames() {
        #expect(TagName.normalised(" #Shopping ") == "shopping")
        #expect(TagName.normalised("two words") == nil)
        #expect(TagName.normalised("123") == nil)
        #expect(TagName.normalised("#") == nil)
        #expect(TagName.normalised("wb") == "wb")
    }

    @Test func emojiKeepsOnlyOne() {
        #expect(EmojiInput.single(from: "🛒") == "🛒")
        #expect(EmojiInput.single(from: "🛒🏠") == "🏠")
        #expect(EmojiInput.single(from: "abc") == nil)
        #expect(EmojiInput.single(from: "1") == nil)
        #expect(EmojiInput.single(from: "👍🏽") == "👍🏽")
        #expect(EmojiInput.single(from: "") == nil)
    }
}

@MainActor
struct ChecklistNotesTagTests {
    let container = Store.inMemory()
    var context: ModelContext { container.mainContext }
    var actions: TaskActions { TaskActions(context: context, calendar: Fixtures.calendar) }

    @Test func checklistEditing() throws {
        let task = try #require(actions.add(line: "Pay window cleaner", now: Fixtures.now))
        actions.addChecklistItem("Check last invoice", to: task)
        actions.addChecklistItem("  ", to: task)
        actions.addChecklistItem("Ask about the gutters", to: task)
        #expect(task.checklist.map(\.text) == ["Check last invoice", "Ask about the gutters"])

        let second = task.checklist[1].id
        actions.toggleChecklistItem(second, in: task)
        #expect(task.snapshot.checklistProgress == "1/2")

        actions.renameChecklistItem(second, to: "Ask about gutters", in: task)
        #expect(task.checklist[1].text == "Ask about gutters")
        #expect(task.checklist[1].done)

        actions.renameChecklistItem(second, to: "", in: task)
        #expect(task.checklist.map(\.text) == ["Check last invoice"])

        actions.removeChecklistItems([task.checklist[0].id], from: task)
        #expect(task.checklist.isEmpty)
        #expect(task.checklistData == nil)
    }

    @Test func notes() throws {
        let task = try #require(actions.add(line: "Pay window cleaner", now: Fixtures.now))
        #expect(actions.addNote("  ", to: task) == nil)
        let note = try #require(actions.addNote("He prefers bank transfer to cash.", to: task, now: Fixtures.date(2026, 12, 12)))
        #expect(task.sortedNotes.map(\.body) == ["He prefers bank transfer to cash."])
        #expect(note.createdAt == Fixtures.date(2026, 12, 12))
        actions.deleteNote(note)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<Note>()).isEmpty)
    }

    @Test func renamingTags() throws {
        let task = try #require(actions.add(line: "Buy dog food #shop #home", now: Fixtures.now))
        let shop = try #require(task.sortedTags.first { $0.name == "shop" })
        try actions.rename(shop, to: "#Shopping")
        #expect(shop.name == "shopping")
        #expect(throws: TaskActions.TagError.taken) { try actions.rename(shop, to: "home") }
        #expect(throws: TaskActions.TagError.invalid) { try actions.rename(shop, to: "two words") }
        #expect(shop.name == "shopping")
        // Smart Add now finds the renamed tag.
        let next = try #require(actions.add(line: "Buy milk #shopping", now: Fixtures.now))
        #expect(next.sortedTags.first?.id == shop.id)
    }

    @Test func deletingATagKeepsItsTasks() throws {
        let task = try #require(actions.add(line: "Buy dog food #shopping #home", now: Fixtures.now))
        let shopping = try #require(task.sortedTags.first { $0.name == "shopping" })
        actions.delete(shopping)
        try context.save()
        #expect(task.sortedTags.map(\.name) == ["home"])
        #expect(try context.fetch(FetchDescriptor<TaskItem>()).count == 1)
    }

    @Test func addingAndRemovingTagsOnATask() throws {
        let task = try #require(actions.add(line: "Fix shed door", now: Fixtures.now))
        let home = actions.tag(named: "home")
        actions.add(home, to: task)
        actions.add(home, to: task)
        #expect(task.sortedTags.map(\.name) == ["home"])
        actions.remove(home, from: task)
        #expect(task.sortedTags.isEmpty)
    }
}
