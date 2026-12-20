import Foundation

/// The number for the app icon now, and the number it should show at each of the coming
/// midnights if nothing changes in between. The midnight numbers are handed to silent local
/// notifications, so the badge rolls over to the new day even when the app is closed.
nonisolated struct BadgePlan: Equatable, Sendable {
    struct Rollover: Equatable, Sendable {
        var at: Date
        var count: Int
    }

    /// How many midnights ahead to schedule, so the badge stays right for a week without opening the app.
    static let daysAhead = 7

    var now: Int
    var rollovers: [Rollover]

    /// `tasks` should be open tasks that are not waiting in the Inbox.
    init(tasks: [TaskSnapshot], calendar: Calendar, now: Date, days: Int = BadgePlan.daysAhead) {
        self.now = badgeCount(tasks, calendar: calendar, now: now)
        let today = calendar.startOfDay(for: now)
        rollovers = (1...max(days, 1)).map { offset in
            let midnight = calendar.adding(days: offset, to: today)
            return Rollover(at: midnight, count: badgeCount(tasks, calendar: calendar, now: midnight))
        }
    }
}
