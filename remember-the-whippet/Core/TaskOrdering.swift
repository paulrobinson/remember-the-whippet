import Foundation

/// Sorts tasks: priority first (1, 2, 3, then none), then latest due date first,
/// so a task that has just fallen due sits at the top of its priority group.
/// Tasks with no due date come last within their priority; the name breaks ties.
nonisolated struct TaskSorter {
    func sorted(_ tasks: [TaskSnapshot]) -> [TaskSnapshot] {
        tasks.sorted(by: areInIncreasingOrder)
    }

    func areInIncreasingOrder(_ a: TaskSnapshot, _ b: TaskSnapshot) -> Bool {
        let rankA = Self.priorityRank(a.priority)
        let rankB = Self.priorityRank(b.priority)
        if rankA != rankB { return rankA < rankB }

        switch (a.due, b.due) {
        case let (dueA?, dueB?) where dueA.date != dueB.date:
            return dueA.date > dueB.date
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        default:
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private static func priorityRank(_ priority: Int) -> Int {
        (1...3).contains(priority) ? priority : 4
    }
}

/// A section of the Due this week view.
nonisolated struct DayGroup: Equatable, Sendable {
    enum Kind: Hashable, Sendable {
        case overdue
        /// A day, as its start-of-day date.
        case day(Date)
        case noDate
    }

    var kind: Kind
    var tasks: [TaskSnapshot]
}

/// Groups tasks under day headings: an Overdue group first, then each day in date order
/// (earliest first), then any tasks with no due date. Each group uses `TaskSorter` order.
nonisolated struct DayGrouper {
    var calendar: Calendar
    var now: Date

    /// Overdue tasks join today's group: a past due date means available to do, not late.
    var mergeOverdueIntoToday = true

    init(calendar: Calendar, now: Date, mergeOverdueIntoToday: Bool = true) {
        self.calendar = calendar
        self.now = now
        self.mergeOverdueIntoToday = mergeOverdueIntoToday
    }

    func groups(_ tasks: [TaskSnapshot]) -> [DayGroup] {
        let evaluator = QueryEvaluator(calendar: calendar, now: now)
        let sorter = TaskSorter()
        var overdue: [TaskSnapshot] = []
        var byDay: [Date: [TaskSnapshot]] = [:]
        var noDate: [TaskSnapshot] = []

        let today = calendar.startOfDay(for: now)
        for task in tasks {
            if mergeOverdueIntoToday, evaluator.isOverdue(task) {
                byDay[today, default: []].append(task)
            } else if evaluator.isOverdue(task) {
                overdue.append(task)
            } else if let due = task.due {
                byDay[calendar.startOfDay(for: due.date), default: []].append(task)
            } else {
                noDate.append(task)
            }
        }

        var result: [DayGroup] = []
        if !overdue.isEmpty {
            result.append(DayGroup(kind: .overdue, tasks: sorter.sorted(overdue)))
        }
        for day in byDay.keys.sorted() {
            result.append(DayGroup(kind: .day(day), tasks: sorter.sorted(byDay[day]!)))
        }
        if !noDate.isEmpty {
            result.append(DayGroup(kind: .noDate, tasks: sorter.sorted(noDate)))
        }
        return result
    }
}

/// The number on the app icon: tasks due today plus overdue tasks, the same as the Due today view.
nonisolated func badgeCount(_ tasks: [TaskSnapshot], calendar: Calendar, now: Date) -> Int {
    let evaluator = QueryEvaluator(calendar: calendar, now: now)
    let query = TaskQuery.or(.due(.today), .overdue)
    return evaluator.filter(tasks, query).count
}


/// How many tasks were completed today that were due today or earlier: the "done" half of
/// the Today ring. Repeating tasks' next copies aren't due yet, so they don't count.
nonisolated func doneTodayCount(_ tasks: [TaskSnapshot], calendar: Calendar, now: Date) -> Int {
    let today = calendar.startOfDay(for: now)
    let tomorrow = calendar.adding(days: 1, to: today)
    return tasks.filter { task in
        guard let completed = task.completedAt, completed >= today, completed < tomorrow,
              let due = task.due else { return false }
        return due.date < tomorrow
    }.count
}

/// The Filter box on each list: keeps tasks whose name, tags or notes contain every word typed.
nonisolated enum TaskFilter {
    static func apply(_ text: String, to tasks: [TaskSnapshot]) -> [TaskSnapshot] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#")) }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return tasks }
        return tasks.filter { task in
            let haystack = ([task.name] + task.tags + task.notes).joined(separator: " ").lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
    }
}
