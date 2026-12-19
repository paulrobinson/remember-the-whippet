import Foundation

/// The calendar used for all date logic in the app: Gregorian, UK conventions,
/// weeks starting on Monday.
nonisolated enum RTWCalendar {
    static func make(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_GB")
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }
}

/// A day of the week. Raw values match `Calendar` weekday numbers (Sunday = 1).
nonisolated enum Weekday: Int, CaseIterable, Codable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    /// Accepts short and full English names, e.g. "mon", "tues", "thursday".
    init?(name: String) {
        switch name.lowercased() {
        case "mon", "monday": self = .monday
        case "tue", "tues", "tuesday": self = .tuesday
        case "wed", "weds", "wednesday": self = .wednesday
        case "thu", "thur", "thurs", "thursday": self = .thursday
        case "fri", "friday": self = .friday
        case "sat", "saturday": self = .saturday
        case "sun", "sunday": self = .sunday
        default: return nil
        }
    }

    /// Position in a Monday-first week (Monday = 0, Sunday = 6).
    var mondayFirstIndex: Int { (rawValue + 5) % 7 }

    var shortName: String {
        switch self {
        case .monday: "Mon"
        case .tuesday: "Tue"
        case .wednesday: "Wed"
        case .thursday: "Thu"
        case .friday: "Fri"
        case .saturday: "Sat"
        case .sunday: "Sun"
        }
    }

    static let workdays: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday]
}

/// A task's due date. Date-only due dates are stored at the start of the day.
nonisolated struct DueDate: Equatable, Hashable, Sendable {
    var date: Date
    var hasTime: Bool
}

nonisolated extension Calendar {
    func adding(days: Int, to date: Date) -> Date {
        self.date(byAdding: .day, value: days, to: date)!
    }

    func weekday(of date: Date) -> Weekday {
        Weekday(rawValue: component(.weekday, from: date))!
    }

    /// Whole days from the start of `from`'s day to the start of `to`'s day.
    func daysBetween(_ from: Date, _ to: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: from), to: startOfDay(for: to)).day!
    }
}

/// Lowercases and splits text into words, dropping commas.
nonisolated func normalisedWords(_ text: String) -> [String] {
    text.lowercased()
        .replacingOccurrences(of: ",", with: " ")
        .split(whereSeparator: { $0.isWhitespace })
        .map(String.init)
}

/// Reads "1st", "2nd", "23rd", "4th" or a plain number. Returns nil for anything else.
nonisolated func ordinalNumber(_ word: String) -> Int? {
    var digits = word
    for suffix in ["st", "nd", "rd", "th"] where digits.hasSuffix(suffix) {
        digits.removeLast(2)
        break
    }
    guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
    return Int(digits)
}

nonisolated func ordinalSuffix(_ n: Int) -> String {
    let tens = n % 100
    if (11...13).contains(tens) { return "\(n)th" }
    switch n % 10 {
    case 1: return "\(n)st"
    case 2: return "\(n)nd"
    case 3: return "\(n)rd"
    default: return "\(n)th"
    }
}
