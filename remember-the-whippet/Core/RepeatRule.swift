import Foundation

/// How a task repeats.
///
/// - `every` repeats on a fixed schedule counted from the previous due date.
/// - `after` repeats a set time after the task is completed.
nonisolated struct RepeatRule: Equatable, Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable { case every, after }
    enum Frequency: String, Codable, Sendable { case daily, weekly, monthly, yearly }

    var kind: Kind
    var frequency: Frequency
    var interval: Int = 1
    /// Weekly: the days it falls on. Monthly with `setPosition`: the single weekday.
    var weekdays: [Weekday] = []
    /// Monthly: a fixed day of the month (1...31, clamped to short months).
    var monthDay: Int? = nil
    /// Monthly: which occurrence of `weekdays[0]` in the month (1...4, or -1 for the last).
    var setPosition: Int? = nil

    /// A short description for chips and the task detail screen, e.g. "Every 2 weeks".
    var summary: String {
        switch kind {
        case .after:
            return "After " + Self.amount(interval, frequency)
        case .every:
            let days = weekdays.sorted { $0.mondayFirstIndex < $1.mondayFirstIndex }
            switch frequency {
            case .weekly where !days.isEmpty:
                let list = days == Weekday.workdays ? "weekday" : days.map(\.shortName).joined(separator: ", ")
                return interval == 1 ? "Every \(list)" : "Every \(interval) weeks on \(list)"
            case .monthly where setPosition != nil && !days.isEmpty:
                let position = setPosition == -1 ? "last" : ordinalSuffix(setPosition!)
                let text = "\(position) \(days[0].shortName)"
                return interval == 1 ? "Every \(text)" : "Every \(interval) months on the \(text)"
            case .monthly where monthDay != nil:
                let unit = interval == 1 ? "month" : "\(interval) months"
                return "Every \(unit) on the \(ordinalSuffix(monthDay!))"
            default:
                return interval == 1 ? "Every \(Self.unitName(frequency))" : "Every \(interval) \(Self.unitName(frequency))s"
            }
        }
    }

    private static func unitName(_ frequency: Frequency) -> String {
        switch frequency {
        case .daily: "day"
        case .weekly: "week"
        case .monthly: "month"
        case .yearly: "year"
        }
    }

    private static func amount(_ interval: Int, _ frequency: Frequency) -> String {
        let unit = unitName(frequency)
        return interval == 1 ? "a \(unit)" : "\(interval) \(unit)s"
    }
}

/// Reads the text after `*` in Smart Add.
///
/// Supported forms: `daily`, `weekly`, `fortnightly`, `monthly`, `yearly`;
/// `every day`, `every 3 days`, `every other week`, `every 2 weeks`, `every month`, `every year`;
/// `every weekday`, `every mon, thu`, `every 2 weeks on mon`;
/// `every month on the 1st`, `every last fri`, `every 2nd tue`, `every month on the last fri`;
/// `after 3 days`, `after a week`, `after 2 months`.
nonisolated enum RepeatRuleParser {
    static func parse(_ text: String) -> RepeatRule? {
        let words = normalisedWords(text).filter { $0 != "and" }
        guard let first = words.first else { return nil }
        let rest = Array(words.dropFirst())
        switch first {
        case "daily": return rest.isEmpty ? RepeatRule(kind: .every, frequency: .daily) : nil
        case "weekly": return rest.isEmpty ? RepeatRule(kind: .every, frequency: .weekly) : nil
        case "fortnightly": return rest.isEmpty ? RepeatRule(kind: .every, frequency: .weekly, interval: 2) : nil
        case "monthly": return rest.isEmpty ? RepeatRule(kind: .every, frequency: .monthly) : nil
        case "yearly", "annually": return rest.isEmpty ? RepeatRule(kind: .every, frequency: .yearly) : nil
        case "after":
            guard let parsed = countAndUnit(rest) else { return nil }
            return RepeatRule(kind: .after, frequency: parsed.1, interval: parsed.0)
        case "every":
            return parseEvery(rest)
        default:
            return nil
        }
    }

    private static func parseEvery(_ words: [String]) -> RepeatRule? {
        guard !words.isEmpty else { return nil }

        if words == ["weekday"] || words == ["weekdays"] {
            return RepeatRule(kind: .every, frequency: .weekly, weekdays: Weekday.workdays)
        }
        if let days = weekdayList(words) {
            return RepeatRule(kind: .every, frequency: .weekly, weekdays: days)
        }
        if words.count == 2, let position = position(words[0]), let weekday = Weekday(name: words[1]) {
            return RepeatRule(kind: .every, frequency: .monthly, weekdays: [weekday], setPosition: position)
        }

        // "<count> <unit>" optionally followed by "on ..."
        let onIndex = words.firstIndex(of: "on")
        let head = onIndex.map { Array(words[..<$0]) } ?? words
        let tail = onIndex.map { Array(words[($0 + 1)...]) } ?? []
        guard let parsed = countAndUnit(head) else { return nil }
        let frequency = parsed.1
        var rule = RepeatRule(kind: .every, frequency: frequency, interval: parsed.0)
        guard onIndex != nil else { return rule }

        switch frequency {
        case .weekly:
            guard let days = weekdayList(tail) else { return nil }
            rule.weekdays = days
            return rule
        case .monthly:
            let details = tail.first == "the" ? Array(tail.dropFirst()) : tail
            if details.count == 1, let day = ordinalNumber(details[0]), (1...31).contains(day) {
                rule.monthDay = day
                return rule
            }
            if details.count == 2, let position = position(details[0]), let weekday = Weekday(name: details[1]) {
                rule.setPosition = position
                rule.weekdays = [weekday]
                return rule
            }
            return nil
        case .daily, .yearly:
            return nil
        }
    }

    /// "3 days", "a week", "other week", "week", "fortnight" → (interval, frequency).
    private static func countAndUnit(_ words: [String]) -> (Int, RepeatRule.Frequency)? {
        let count: Int
        let unitWord: String
        switch words.count {
        case 1:
            count = 1
            unitWord = words[0]
        case 2:
            switch words[0] {
            case "a", "an", "one": count = 1
            case "other": count = 2
            default:
                guard let number = Int(words[0]), number > 0 else { return nil }
                count = number
            }
            unitWord = words[1]
        default:
            return nil
        }
        switch unitWord {
        case "day", "days": return (count, .daily)
        case "week", "weeks": return (count, .weekly)
        case "fortnight", "fortnights": return (count * 2, .weekly)
        case "month", "months": return (count, .monthly)
        case "year", "years": return (count, .yearly)
        default: return nil
        }
    }

    private static func weekdayList(_ words: [String]) -> [Weekday]? {
        guard !words.isEmpty else { return nil }
        var days: [Weekday] = []
        for word in words {
            guard let day = Weekday(name: word) else { return nil }
            if !days.contains(day) { days.append(day) }
        }
        return days.sorted { $0.mondayFirstIndex < $1.mondayFirstIndex }
    }

    private static func position(_ word: String) -> Int? {
        switch word {
        case "first", "1st": 1
        case "second", "2nd": 2
        case "third", "3rd": 3
        case "fourth", "4th": 4
        case "last": -1
        default: nil
        }
    }
}

/// Works out when a repeating task is next due, and postpones tasks.
nonisolated struct RepeatScheduler {
    var calendar: Calendar

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    /// The due date of the next occurrence once the current one is completed.
    ///
    /// For `every` rules this is the next scheduled date after the current due date,
    /// even if that is still in the past: missed dates catch up one at a time.
    /// Without a due date, the schedule counts from the completion day.
    /// A due time carries over to the next occurrence.
    func nextDue(current: DueDate?, completedAt: Date, rule: RepeatRule) -> DueDate {
        let interval = max(rule.interval, 1)
        let nextDay: Date
        switch rule.kind {
        case .after:
            nextDay = add(rule.frequency, interval, to: calendar.startOfDay(for: completedAt))
        case .every:
            let base = calendar.startOfDay(for: current?.date ?? completedAt)
            nextDay = nextScheduledDay(after: base, rule: rule, interval: interval)
        }
        return keepingTime(of: current, on: nextDay)
    }

    /// Moves a task on by one day, keeping any time. A task with no due date becomes due tomorrow.
    func postponed(_ due: DueDate?, now: Date) -> DueDate {
        guard let due else {
            return DueDate(date: calendar.adding(days: 1, to: calendar.startOfDay(for: now)), hasTime: false)
        }
        // An overdue task moves to tomorrow, so postponing always takes it out of today.
        let tomorrow = calendar.adding(days: 1, to: calendar.startOfDay(for: now))
        let next = calendar.adding(days: 1, to: due.date)
        guard calendar.startOfDay(for: next) < tomorrow else {
            return DueDate(date: next, hasTime: due.hasTime)
        }
        return keepingTime(of: due, on: tomorrow)
    }

    // MARK: - Helpers

    private func keepingTime(of current: DueDate?, on day: Date) -> DueDate {
        guard let current, current.hasTime else { return DueDate(date: day, hasTime: false) }
        let time = calendar.dateComponents([.hour, .minute], from: current.date)
        let date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day)!
        return DueDate(date: date, hasTime: true)
    }

    private func add(_ frequency: RepeatRule.Frequency, _ count: Int, to date: Date) -> Date {
        switch frequency {
        case .daily: calendar.date(byAdding: .day, value: count, to: date)!
        case .weekly: calendar.date(byAdding: .day, value: 7 * count, to: date)!
        case .monthly: calendar.date(byAdding: .month, value: count, to: date)!
        case .yearly: calendar.date(byAdding: .year, value: count, to: date)!
        }
    }

    private func nextScheduledDay(after base: Date, rule: RepeatRule, interval: Int) -> Date {
        switch rule.frequency {
        case .daily, .yearly:
            return add(rule.frequency, interval, to: base)
        case .weekly:
            guard !rule.weekdays.isEmpty else { return add(.weekly, interval, to: base) }
            let baseWeek = startOfWeek(base)
            for offset in 1...(7 * interval + 7) {
                let day = calendar.adding(days: offset, to: base)
                let weeksApart = calendar.daysBetween(baseWeek, startOfWeek(day)) / 7
                if weeksApart % interval == 0, rule.weekdays.contains(calendar.weekday(of: day)) {
                    return day
                }
            }
            return add(.weekly, interval, to: base)
        case .monthly:
            if let monthDay = rule.monthDay {
                for step in 0...24 {
                    let month = startOfMonth(base, plusMonths: step * interval)
                    let day = min(monthDay, daysInMonth(month))
                    let candidate = calendar.adding(days: day - 1, to: month)
                    if candidate > base { return candidate }
                }
            }
            if let position = rule.setPosition, let weekday = rule.weekdays.first {
                for step in 0...24 {
                    let month = startOfMonth(base, plusMonths: step * interval)
                    if let candidate = nthWeekday(position, weekday, in: month), candidate > base {
                        return candidate
                    }
                }
            }
            return add(.monthly, interval, to: base)
        }
    }

    private func startOfWeek(_ date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)!.start
    }

    private func startOfMonth(_ date: Date, plusMonths months: Int) -> Date {
        var components = calendar.dateComponents([.year, .month], from: date)
        components.day = 1
        let first = calendar.date(from: components)!
        return calendar.date(byAdding: .month, value: months, to: first)!
    }

    private func daysInMonth(_ monthStart: Date) -> Int {
        calendar.range(of: .day, in: .month, for: monthStart)!.count
    }

    /// The nth (or last, when `position` is -1) given weekday of the month starting at `monthStart`.
    private func nthWeekday(_ position: Int, _ weekday: Weekday, in monthStart: Date) -> Date? {
        let length = daysInMonth(monthStart)
        if position == -1 {
            let lastDay = calendar.adding(days: length - 1, to: monthStart)
            let back = (calendar.weekday(of: lastDay).rawValue - weekday.rawValue + 7) % 7
            return calendar.adding(days: -back, to: lastDay)
        }
        let offset = (weekday.rawValue - calendar.weekday(of: monthStart).rawValue + 7) % 7
        let day = 1 + offset + 7 * (position - 1)
        guard day <= length else { return nil }
        return calendar.adding(days: day - 1, to: monthStart)
    }
}
