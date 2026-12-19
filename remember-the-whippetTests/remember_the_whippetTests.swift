import Foundation
@testable import remember_the_whippet

/// Shared test setup. "Now" is Saturday 19 December 2026, 10:00 in London.
nonisolated enum Fixtures {
    static let calendar = RTWCalendar.make(timeZone: TimeZone(identifier: "Europe/London")!)
    static let now = date(2026, 12, 19, 10, 0)

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func day(_ year: Int, _ month: Int, _ day: Int) -> DueDate {
        DueDate(date: date(year, month, day), hasTime: false)
    }

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> DueDate {
        DueDate(date: date(year, month, day, hour, minute), hasTime: true)
    }

    /// The example tasks used in the spec's mock-ups.
    static let bookCarService = TaskSnapshot(name: "Book car service", due: day(2026, 12, 19), priority: 1)
    static let renewCarTax = TaskSnapshot(name: "Renew car tax", due: day(2026, 12, 19), priority: 3)
    static let orderPrinterInk = TaskSnapshot(name: "Order printer ink", due: day(2026, 12, 18), priority: 3)
    static let buyDogFood = TaskSnapshot(name: "Buy dog food", due: day(2026, 12, 20), tags: ["shopping"])
    static let payWindowCleaner = TaskSnapshot(
        name: "Pay window cleaner", due: day(2026, 12, 25), priority: 2, tags: ["home", "money"],
        isRepeating: true, notes: ["He prefers bank transfer to cash."], checklistTotal: 2, checklistDone: 1)
    static let fixShedDoor = TaskSnapshot(name: "Fix shed door", tags: ["home"])
    static let oldTask = TaskSnapshot(name: "Water the plants", due: day(2026, 12, 15), priority: 3, completedAt: date(2026, 12, 15, 18))
    static let nextMonth = TaskSnapshot(name: "Book holiday", due: day(2027, 1, 20), priority: 2)

    static let allTasks = [bookCarService, renewCarTax, orderPrinterInk, buyDogFood, payWindowCleaner, fixShedDoor, oldTask, nextMonth]
}
