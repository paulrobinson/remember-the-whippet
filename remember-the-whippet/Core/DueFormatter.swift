import Foundation

/// Turns due dates into the short words shown on task cards and day headings.
nonisolated struct DueFormatter {
    var calendar: Calendar
    var now: Date

    init(calendar: Calendar, now: Date) {
        self.calendar = calendar
        self.now = now
    }

    private var today: Date { calendar.startOfDay(for: now) }

    /// "Today", "Tomorrow", "Yesterday", a weekday ("Thu") within the coming week,
    /// otherwise "3 Jan" (with the year when it isn't this year). A time is added as "09:30".
    func label(_ due: DueDate) -> String {
        let offset = calendar.daysBetween(today, due.date)
        let day: String
        switch offset {
        case 0: day = "Today"
        case 1: day = "Tomorrow"
        case -1: day = "Yesterday"
        case 2...6: day = format(due.date, "EEE")
        default:
            let sameYear = calendar.component(.year, from: due.date) == calendar.component(.year, from: today)
            day = format(due.date, sameYear ? "d MMM" : "d MMM yyyy")
        }
        return due.hasTime ? "\(day) \(format(due.date, "HH:mm"))" : day
    }

    /// Headings for Due this week: "Today, Sat 19 Dec", "Tomorrow, Sun 20 Dec", "Wed 23 Dec".
    func dayHeading(_ day: Date) -> String {
        let date = format(day, "EEE d MMM")
        switch calendar.daysBetween(today, day) {
        case 0: return "Today, \(date)"
        case 1: return "Tomorrow, \(date)"
        default: return date
        }
    }

    /// Due before today. Overdue dates show in red.
    /// "Tue 22 Dec", for the line under Today's title.
    func shortDate(_ date: Date) -> String {
        format(date, "EEE d MMM")
    }

    func isOverdue(_ due: DueDate) -> Bool {
        calendar.startOfDay(for: due.date) < today
    }

    func isToday(_ due: DueDate) -> Bool {
        calendar.isDate(due.date, inSameDayAs: today)
    }

    private func format(_ date: Date, _ template: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = template
        return formatter.string(from: date)
    }
}
