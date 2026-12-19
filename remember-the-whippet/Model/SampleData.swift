import Foundation
import SwiftData

/// The example tasks from the spec's mock-ups, with dates relative to today.
/// RTW Preview fills an empty store with these on first launch.
@MainActor
enum SampleData {
    static func seedIfNeeded(_ context: ModelContext) {
        guard Store.isPreviewApp, !Store.isRunningTests else { return }
        let count = (try? context.fetchCount(FetchDescriptor<TaskItem>())) ?? 0
        guard count == 0 else { return }
        insert(into: context)
    }

    /// Deletes every task, tag, note and smart list, then adds the samples again.
    static func reset(_ context: ModelContext) {
        try? context.delete(model: TaskItem.self)
        try? context.delete(model: Note.self)
        try? context.delete(model: Tag.self)
        try? context.delete(model: SmartList.self)
        insert(into: context)
        try? context.save()
    }

    static func insert(into context: ModelContext, now: Date = .now) {
        let calendar = RTWCalendar.make()
        let today = calendar.startOfDay(for: now)
        // The two smart lists from the sidebar mock-up.
        context.insert(SmartList(name: "Top priority", query: "priority:1", sortOrder: 0))
        context.insert(SmartList(name: "No due date", query: "due:none", sortOrder: 1))
        func day(_ offset: Int) -> DueDate {
            DueDate(date: calendar.adding(days: offset, to: today), hasTime: false)
        }

        let home = Tag(name: "home", colourName: "blue", emoji: "🏠")
        let shopping = Tag(name: "shopping", colourName: "purple", emoji: "🛒")
        let money = Tag(name: "money", colourName: "green", emoji: "💷")
        let car = Tag(name: "car", colourName: "orange", emoji: "🚗")
        [home, shopping, money, car].forEach(context.insert)

        func task(_ name: String, _ due: DueDate?, _ priority: Int, _ tags: [Tag] = []) -> TaskItem {
            let task = TaskItem(name: name)
            task.due = due
            task.priority = priority
            task.createdAt = now
            context.insert(task)
            task.tags = tags
            return task
        }

        _ = task("Book car service", day(0), 1, [car])
        _ = task("Renew car tax", day(0), 3, [car])
        _ = task("Order printer ink", day(-1), 3)
        _ = task("Buy dog food", day(1), 0, [shopping])
        let cleaner = task("Pay window cleaner", day(6), 2, [home, money])
        cleaner.repeatRule = RepeatRule(kind: .every, frequency: .monthly)
        cleaner.checklist = [
            ChecklistItem(text: "Check last invoice"),
            ChecklistItem(text: "Ask about the gutters", done: true),
        ]
        let note = Note(body: "He prefers bank transfer to cash.", createdAt: calendar.adding(days: -7, to: now))
        context.insert(note)
        note.task = cleaner
        _ = task("Fix shed door", nil, 0, [home])
        _ = task("Book holiday", day(32), 2)
        let plants = task("Water the plants", day(0), 3)
        plants.repeatRule = RepeatRule(kind: .after, frequency: .daily, interval: 3)
    }
}
