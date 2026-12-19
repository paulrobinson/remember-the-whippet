import Foundation

/// The parts of a task that queries, sorting and grouping look at.
/// The SwiftData model (milestone 2) converts to this.
nonisolated struct TaskSnapshot: Equatable, Sendable, Identifiable {
    var id = UUID()
    var name: String
    var due: DueDate?
    /// 1, 2 or 3; 0 means no priority.
    var priority: Int = 0
    var tags: [String] = []
    var completedAt: Date?
    var isRepeating = false
    var notes: [String] = []
    var checklistTotal = 0
    var checklistDone = 0

    var isCompleted: Bool { completedAt != nil }

    /// "3/7" for the task card, or nil when there is no checklist.
    var checklistProgress: String? {
        checklistTotal > 0 ? "\(checklistDone)/\(checklistTotal)" : nil
    }
}

/// A parsed search or smart list query.
nonisolated indirect enum TaskQuery: Equatable, Sendable {
    case all
    case and(TaskQuery, TaskQuery)
    case or(TaskQuery, TaskQuery)
    case not(TaskQuery)
    case due(DueFilter)
    case overdue
    /// 0 matches tasks with no priority.
    case priority(Int)
    /// nil matches tasks with no tags.
    case tag(String?)
    case completed
    case repeating
    case has(HasFilter)
    case text(String)

    enum DueFilter: Equatable, Sendable {
        case today, tomorrow, yesterday
        /// The next 7 days, starting today.
        case thisWeek
        /// The 7 days before today.
        case lastWeek
        case none
        /// A specific day (start of day).
        case on(Date)
    }

    enum HasFilter: Equatable, Sendable { case notes, checklist }

    /// Whether `completed` appears anywhere. If not, completed tasks are hidden.
    var mentionsCompleted: Bool {
        switch self {
        case .completed: true
        case .and(let a, let b), .or(let a, let b): a.mentionsCompleted || b.mentionsCompleted
        case .not(let q): q.mentionsCompleted
        default: false
        }
    }
}

nonisolated struct QueryError: Error, Equatable, Sendable {
    var message: String
}

/// Reads the query language used by search and smart lists.
///
/// Operators: `due:` (`today`, `tomorrow`, `yesterday`, `"this week"`, `"last week"`, `none`
/// or a date such as `"3 jan"`), `overdue`, `priority:` (`1`, `2`, `3`, `none`), `tag:` (a name or
/// `none`), `completed`, `repeating`, `has:` (`notes`, `checklist`). Other words are free text,
/// matched against the task name and notes; quote a phrase to keep it together.
/// Combine with `AND`, `OR`, `NOT` (upper case) and brackets; words next to each other mean AND.
/// `NOT` binds tightest, then AND, then OR. An empty query matches every task.
nonisolated struct QueryParser {
    var calendar: Calendar
    var now: Date

    init(calendar: Calendar, now: Date) {
        self.calendar = calendar
        self.now = now
    }

    func parse(_ text: String) throws -> TaskQuery {
        var tokens = try Self.tokenize(text)[...]
        if tokens.isEmpty { return .all }
        let query = try parseOr(&tokens)
        if let extra = tokens.first {
            throw QueryError(message: extra == .closeParen ? "There is a ) without a matching (." : "The query has something extra at the end.")
        }
        return query
    }

    // MARK: - Tokens

    enum Token: Equatable {
        case openParen, closeParen, and, or, not
        case word(String)
        /// Quoted free text.
        case phrase(String)
        /// key:value, value already unquoted.
        case keyValue(String, String)
    }

    static func tokenize(_ text: String) throws -> [Token] {
        var tokens: [Token] = []
        var index = text.startIndex

        func readQuoted() throws -> String {
            // `index` points at the opening quote.
            let start = text.index(after: index)
            guard let end = text[start...].firstIndex(of: "\"") else {
                throw QueryError(message: "A quote is missing its closing \".")
            }
            index = text.index(after: end)
            return String(text[start..<end])
        }

        while index < text.endIndex {
            let char = text[index]
            if char.isWhitespace {
                index = text.index(after: index)
            } else if char == "(" {
                tokens.append(.openParen)
                index = text.index(after: index)
            } else if char == ")" {
                tokens.append(.closeParen)
                index = text.index(after: index)
            } else if char == "\"" {
                tokens.append(.phrase(try readQuoted()))
            } else {
                var word = ""
                while index < text.endIndex, !text[index].isWhitespace, !"()\"".contains(text[index]) {
                    word.append(text[index])
                    index = text.index(after: index)
                }
                if word.hasSuffix(":"), index < text.endIndex, text[index] == "\"" {
                    tokens.append(.keyValue(String(word.dropLast()).lowercased(), try readQuoted()))
                    continue
                }
                switch word {
                case "AND": tokens.append(.and)
                case "OR": tokens.append(.or)
                case "NOT": tokens.append(.not)
                default:
                    if let colon = word.firstIndex(of: ":"), colon != word.startIndex {
                        let key = word[..<colon].lowercased()
                        let value = String(word[word.index(after: colon)...])
                        if Self.keys.contains(key) {
                            tokens.append(.keyValue(key, value))
                            continue
                        }
                    }
                    tokens.append(.word(word))
                }
            }
        }
        return tokens
    }

    private static let keys: Set<String> = ["due", "priority", "tag", "has"]

    // MARK: - Grammar

    private func parseOr(_ tokens: inout ArraySlice<Token>) throws -> TaskQuery {
        var left = try parseAnd(&tokens)
        while tokens.first == .or {
            tokens.removeFirst()
            left = .or(left, try parseAnd(&tokens))
        }
        return left
    }

    private func parseAnd(_ tokens: inout ArraySlice<Token>) throws -> TaskQuery {
        var left = try parseUnary(&tokens)
        while let next = tokens.first, next != .or, next != .closeParen {
            if next == .and { tokens.removeFirst() }
            left = .and(left, try parseUnary(&tokens))
        }
        return left
    }

    private func parseUnary(_ tokens: inout ArraySlice<Token>) throws -> TaskQuery {
        guard let token = tokens.popFirst() else {
            throw QueryError(message: "The query ends too early.")
        }
        switch token {
        case .not:
            return .not(try parseUnary(&tokens))
        case .openParen:
            let inner = try parseOr(&tokens)
            guard tokens.popFirst() == .closeParen else {
                throw QueryError(message: "A ( is missing its closing ).")
            }
            return inner
        case .closeParen:
            throw QueryError(message: "There is a ) without a matching (.")
        case .and, .or:
            throw QueryError(message: "AND and OR need something on both sides.")
        case .phrase(let text):
            return .text(text)
        case .word(let word):
            switch word.lowercased() {
            case "overdue": return .overdue
            case "completed": return .completed
            case "repeating": return .repeating
            default: return .text(word)
            }
        case .keyValue(let key, let value):
            return try keyValueQuery(key, value)
        }
    }

    private func keyValueQuery(_ key: String, _ rawValue: String) throws -> TaskQuery {
        let value = rawValue.lowercased().trimmingCharacters(in: .whitespaces)
        switch key {
        case "due":
            switch value {
            case "today": return .due(.today)
            case "tomorrow": return .due(.tomorrow)
            case "yesterday": return .due(.yesterday)
            case "this week": return .due(.thisWeek)
            case "last week": return .due(.lastWeek)
            case "none": return .due(.none)
            default:
                if let date = DueDateParser(calendar: calendar, now: now).parse(value) {
                    return .due(.on(calendar.startOfDay(for: date.date)))
                }
                throw QueryError(message: "due: doesn't understand \"\(rawValue)\".")
            }
        case "priority":
            switch value {
            case "1": return .priority(1)
            case "2": return .priority(2)
            case "3": return .priority(3)
            case "none": return .priority(0)
            default: throw QueryError(message: "priority: must be 1, 2, 3 or none.")
            }
        case "tag":
            guard !value.isEmpty else { throw QueryError(message: "tag: needs a tag name.") }
            return .tag(value == "none" ? nil : value)
        case "has":
            switch value {
            case "notes", "note": return .has(.notes)
            case "checklist", "subtasks": return .has(.checklist)
            default: throw QueryError(message: "has: must be notes or checklist.")
            }
        default:
            return .text("\(key):\(rawValue)")
        }
    }
}

/// Decides which tasks a query matches.
nonisolated struct QueryEvaluator {
    var calendar: Calendar
    var now: Date

    init(calendar: Calendar, now: Date) {
        self.calendar = calendar
        self.now = now
    }

    private var today: Date { calendar.startOfDay(for: now) }

    /// Tasks matching the query. Completed tasks are left out unless the query mentions `completed`.
    func filter(_ tasks: [TaskSnapshot], _ query: TaskQuery) -> [TaskSnapshot] {
        let includeCompleted = query.mentionsCompleted
        return tasks.filter { (includeCompleted || !$0.isCompleted) && matches($0, query) }
    }

    func matches(_ task: TaskSnapshot, _ query: TaskQuery) -> Bool {
        switch query {
        case .all:
            return true
        case .and(let a, let b):
            return matches(task, a) && matches(task, b)
        case .or(let a, let b):
            return matches(task, a) || matches(task, b)
        case .not(let q):
            return !matches(task, q)
        case .overdue:
            return isOverdue(task)
        case .priority(let level):
            return task.priority == level
        case .tag(let name):
            guard let name else { return task.tags.isEmpty }
            return task.tags.contains { $0.lowercased() == name }
        case .completed:
            return task.isCompleted
        case .repeating:
            return task.isRepeating
        case .has(.notes):
            return !task.notes.isEmpty
        case .has(.checklist):
            return task.checklistTotal > 0
        case .text(let text):
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            return task.name.range(of: text, options: options) != nil
                || task.notes.contains { $0.range(of: text, options: options) != nil }
        case .due(let filter):
            return matchesDue(task, filter)
        }
    }

    func isOverdue(_ task: TaskSnapshot) -> Bool {
        guard !task.isCompleted, let due = task.due else { return false }
        return calendar.startOfDay(for: due.date) < today
    }

    private func matchesDue(_ task: TaskSnapshot, _ filter: TaskQuery.DueFilter) -> Bool {
        guard let due = task.due else { return filter == .none }
        let offset = calendar.daysBetween(today, due.date)
        switch filter {
        case .none: return false
        case .today: return offset == 0
        case .tomorrow: return offset == 1
        case .yesterday: return offset == -1
        case .thisWeek: return (0...6).contains(offset)
        case .lastWeek: return (-7 ... -1).contains(offset)
        case .on(let day): return calendar.isDate(due.date, inSameDayAs: day)
        }
    }
}

/// The four views at the top of the sidebar.
nonisolated enum BuiltInView: String, CaseIterable, Sendable {
    case dueToday, dueTomorrow, dueThisWeek, allTasks

    var title: String {
        switch self {
        case .dueToday: "Due today"
        case .dueTomorrow: "Due tomorrow"
        case .dueThisWeek: "Due this week"
        case .allTasks: "All tasks"
        }
    }

    var query: String {
        switch self {
        case .dueToday: "due:today OR overdue"
        case .dueTomorrow: "due:tomorrow"
        case .dueThisWeek: "due:\"this week\" OR overdue"
        case .allTasks: "NOT completed"
        }
    }

    /// Due this week shows tasks grouped by day; the others are a single sorted list.
    var groupsByDay: Bool { self == .dueThisWeek }
}
