import Foundation

/// Reads due dates written in plain words, UK style (day before month).
///
/// Supported forms:
/// - `today`, `tod`, `tomorrow`, `tom`, `tmrw`, `yesterday`
/// - a weekday (`fri`, `friday`): the next one, counting today
/// - `in 3 days`, `in 2 weeks`, `in a month`, `in 1 year`, `in a fortnight`
/// - `3 jan`, `3rd january`, `jan 3`, `3 jan 2027`, `3/1`, `3/1/27`, `2027-01-03`
///   (with no year, a date already past this year means next year)
/// - any of the above followed by a time: `9am`, `9:30am`, `9 pm`, `14:00`, `noon`;
///   `at` before the time is allowed; a time on its own means today
nonisolated struct DueDateParser {
    var calendar: Calendar
    var now: Date

    init(calendar: Calendar, now: Date) {
        self.calendar = calendar
        self.now = now
    }

    private var today: Date { calendar.startOfDay(for: now) }

    func parse(_ text: String) -> DueDate? {
        var words = normalisedWords(text)
        guard !words.isEmpty else { return nil }

        var time: (hour: Int, minute: Int)?
        if let last = words.last, let parsed = Self.parseTime(last) {
            time = parsed
            words.removeLast()
        } else if words.count >= 2, let parsed = Self.parseTime(words[words.count - 2] + words[words.count - 1]) {
            time = parsed
            words.removeLast(2)
        }
        if time != nil, words.last == "at" {
            words.removeLast()
        }

        let day: Date
        if words.isEmpty {
            guard time != nil else { return nil }
            day = today
        } else {
            guard let parsedDay = parseDay(words) else { return nil }
            day = parsedDay
        }

        if let time {
            let date = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day)!
            return DueDate(date: date, hasTime: true)
        }
        return DueDate(date: day, hasTime: false)
    }

    // MARK: - Days

    private func parseDay(_ words: [String]) -> Date? {
        switch words.joined(separator: " ") {
        case "today", "tod": return today
        case "tomorrow", "tom", "tmrw", "tmr": return calendar.adding(days: 1, to: today)
        case "yesterday": return calendar.adding(days: -1, to: today)
        default: break
        }
        if words.count == 1, let weekday = Weekday(name: words[0]) {
            return nextOccurrence(of: weekday)
        }
        if words.first == "in" {
            return relativeDate(Array(words.dropFirst()))
        }
        if words.count <= 3 {
            return explicitDate(words)
        }
        return nil
    }

    /// The next day falling on `weekday`, counting today.
    private func nextOccurrence(of weekday: Weekday) -> Date {
        let current = calendar.component(.weekday, from: today)
        let offset = (weekday.rawValue - current + 7) % 7
        return calendar.adding(days: offset, to: today)
    }

    private func relativeDate(_ words: [String]) -> Date? {
        guard let parsed = countAndUnit(words) else { return nil }
        return calendar.date(byAdding: parsed.1.component, value: parsed.0 * parsed.1.multiplier, to: today)
    }

    private struct Unit {
        var component: Calendar.Component
        var multiplier: Int
    }

    private func countAndUnit(_ words: [String]) -> (Int, Unit)? {
        guard words.count == 2 else { return nil }
        let count: Int
        switch words[0] {
        case "a", "an", "one": count = 1
        default:
            guard let number = Int(words[0]), number > 0 else { return nil }
            count = number
        }
        switch words[1] {
        case "day", "days": return (count, Unit(component: .day, multiplier: 1))
        case "week", "weeks": return (count, Unit(component: .day, multiplier: 7))
        case "fortnight", "fortnights": return (count, Unit(component: .day, multiplier: 14))
        case "month", "months": return (count, Unit(component: .month, multiplier: 1))
        case "year", "years": return (count, Unit(component: .year, multiplier: 1))
        default: return nil
        }
    }

    private func explicitDate(_ words: [String]) -> Date? {
        var day: Int?
        var month: Int?
        var year: Int?

        if words.count == 1 {
            let word = words[0]
            if word.contains("/") {
                let parts = word.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
                guard parts.count == 2 || parts.count == 3 else { return nil }
                day = Int(parts[0])
                month = Int(parts[1])
                if parts.count == 3 {
                    guard let parsedYear = Self.parseYear(parts[2]) else { return nil }
                    year = parsedYear
                }
            } else if word.contains("-") {
                let parts = word.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
                guard parts.count == 3, parts[0].count == 4 else { return nil }
                year = Int(parts[0])
                month = Int(parts[1])
                day = Int(parts[2])
            } else {
                return nil
            }
        } else {
            // "3 jan", "jan 3", "3 jan 2027", "jan 3 2027"
            var rest = words
            if rest.count == 3 {
                guard let parsedYear = Self.parseYear(rest.removeLast()) else { return nil }
                year = parsedYear
            }
            guard rest.count == 2 else { return nil }
            if let m = Self.monthNumber(rest[1]), let d = ordinalNumber(rest[0]) {
                month = m
                day = d
            } else if let m = Self.monthNumber(rest[0]), let d = ordinalNumber(rest[1]) {
                month = m
                day = d
            } else {
                return nil
            }
        }

        guard let day, let month else { return nil }
        if let year {
            return validDate(year: year, month: month, day: day)
        }
        let thisYear = calendar.component(.year, from: today)
        if let candidate = validDate(year: thisYear, month: month, day: day), candidate >= today {
            return candidate
        }
        return validDate(year: thisYear + 1, month: month, day: day)
    }

    /// Builds a date only if the day really exists in that month.
    private func validDate(year: Int, month: Int, day: Int) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return date
    }

    static func monthNumber(_ word: String) -> Int? {
        let months = [
            ["jan", "january"], ["feb", "february"], ["mar", "march"], ["apr", "april"],
            ["may"], ["jun", "june"], ["jul", "july"], ["aug", "august"],
            ["sep", "sept", "september"], ["oct", "october"], ["nov", "november"], ["dec", "december"],
        ]
        return months.firstIndex(where: { $0.contains(word) }).map { $0 + 1 }
    }

    static func parseYear(_ word: String) -> Int? {
        guard word.allSatisfy(\.isNumber), let value = Int(word) else { return nil }
        switch word.count {
        case 2: return 2000 + value
        case 4: return value
        default: return nil
        }
    }

    // MARK: - Times

    /// Reads `9am`, `9:30am`, `9.30pm`, `12pm`, `14:00`, `noon`, `midday`, `midnight`.
    /// A bare number such as `9` is not a time.
    static func parseTime(_ raw: String) -> (hour: Int, minute: Int)? {
        switch raw {
        case "noon", "midday": return (12, 0)
        case "midnight": return (0, 0)
        default: break
        }
        var text = raw
        var meridiem: String?
        if text.hasSuffix("am") || text.hasSuffix("pm") {
            meridiem = String(text.suffix(2))
            text.removeLast(2)
        }
        let parts = text.replacingOccurrences(of: ".", with: ":")
            .split(separator: ":", omittingEmptySubsequences: false)
            .map(String.init)
        guard parts.count == 1 || parts.count == 2,
              parts[0].count <= 2,
              parts[0].allSatisfy(\.isNumber),
              let hour = Int(parts[0]) else { return nil }
        var minute = 0
        if parts.count == 2 {
            guard parts[1].count == 2, parts[1].allSatisfy(\.isNumber),
                  let parsedMinute = Int(parts[1]), (0...59).contains(parsedMinute) else { return nil }
            minute = parsedMinute
        }
        if let meridiem {
            guard (1...12).contains(hour) else { return nil }
            let base = hour % 12
            return (meridiem == "pm" ? base + 12 : base, minute)
        }
        guard parts.count == 2, (0...23).contains(hour) else { return nil }
        return (hour, minute)
    }
}
