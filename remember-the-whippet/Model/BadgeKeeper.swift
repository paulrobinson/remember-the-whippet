import Foundation
import SwiftData
import UserNotifications

/// Keeps the number on the app icon right: the Due today count now, and at each coming midnight
/// through silent local notifications that carry only a badge number (no alert, no sound).
@MainActor
final class BadgeKeeper {
    static let shared = BadgeKeeper()

    private let calendar: Calendar
    private static let idPrefix = "badge.midnight."

    init(calendar: Calendar = RTWCalendar.make()) {
        self.calendar = calendar
    }

    /// The plan for the tasks in this store: open tasks that are not waiting in the Inbox.
    func plan(_ context: ModelContext, now: Date = .now) -> BadgePlan {
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { !$0.inInbox && $0.completedAt == nil })
        let tasks = (try? context.fetch(descriptor)) ?? []
        return BadgePlan(tasks: tasks.map(\.snapshot), calendar: calendar, now: now)
    }

    func update(_ context: ModelContext, now: Date = .now) async {
        guard !Store.isRunningTests else { return }
        let plan = plan(context, now: now)
        let center = UNUserNotificationCenter.current()
        guard await allowed(center) else { return }
        try? await center.setBadgeCount(plan.now)

        let ids = (1...BadgePlan.daysAhead).map { Self.idPrefix + String($0) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        for (index, rollover) in plan.rollovers.enumerated() where index < ids.count {
            let content = UNMutableNotificationContent()
            content.badge = NSNumber(value: rollover.count)
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: rollover.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: ids[index], content: content, trigger: trigger))
        }
    }

    /// Asks once for badge permission only. Alerts and sounds are never asked for.
    private func allowed(_ center: UNUserNotificationCenter) async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.badge])) ?? false
        case .denied:
            return false
        default:
            return true
        }
    }
}
