import Foundation

/// One completed task waiting to be written to the completed-task log.
nonisolated struct CompletionLogEntry: Codable, Equatable, Sendable {
    var taskID: UUID
    var completedAt: Date
    var name: String
    var dueDate: Date?
    var dueHasTime: Bool
    var priority: Int
    var tags: [String]
    var repeatSummary: String?
    /// Written only after this moment, so an undone completion never reaches the file.
    var readyAt: Date
}

/// Rows waiting to be written. Kept by the app until the folder can be reached.
nonisolated struct CompletionLogQueue: Codable, Equatable, Sendable {
    /// How long a completion can still be undone before its row is written.
    static let undoWindow: TimeInterval = 6

    var entries: [CompletionLogEntry] = []

    mutating func add(_ entry: CompletionLogEntry) {
        cancel(taskID: entry.taskID)
        entries.append(entry)
    }

    /// Undo: the completion never reaches the log.
    mutating func cancel(taskID: UUID) {
        entries.removeAll { $0.taskID == taskID }
    }

    /// Rows whose Undo window has passed, oldest first.
    func ready(at now: Date) -> [CompletionLogEntry] {
        entries.filter { $0.readyAt <= now }.sorted { $0.completedAt < $1.completedAt }
    }

    mutating func remove(_ written: [CompletionLogEntry]) {
        entries.removeAll { written.contains($0) }
    }
}

/// The CSV format: one file per year, e.g. "Completed 2026.csv".
nonisolated enum CompletionLogCSV {
    static let header = "Completed,Name,Due,Priority,Tags,Repeat"

    static func fileName(year: Int) -> String {
        "Completed \(year).csv"
    }

    static func year(of entry: CompletionLogEntry, calendar: Calendar) -> Int {
        calendar.component(.year, from: entry.completedAt)
    }

    /// Dates are written as 2026-12-15 13:42 so Numbers and Excel read them as dates.
    static func line(_ entry: CompletionLogEntry, calendar: Calendar) -> String {
        let completed = stamp(entry.completedAt, withTime: true, calendar: calendar)
        let due = entry.dueDate.map { stamp($0, withTime: entry.dueHasTime, calendar: calendar) } ?? ""
        let priority = entry.priority > 0 ? String(entry.priority) : ""
        return [completed, entry.name, due, priority, entry.tags.joined(separator: " "), entry.repeatSummary ?? ""]
            .map(escape)
            .joined(separator: ",")
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func stamp(_ date: Date, withTime: Bool, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        return withTime ? day + String(format: " %02d:%02d", c.hour ?? 0, c.minute ?? 0) : day
    }

    /// Appends rows to the right year's file in the folder, creating it with a header first.
    /// Throws if the folder can't be written; nothing is lost because the caller keeps the rows.
    static func append(_ entries: [CompletionLogEntry], to folder: URL, calendar: Calendar) throws {
        let byYear = Dictionary(grouping: entries) { year(of: $0, calendar: calendar) }
        for (year, rows) in byYear.sorted(by: { $0.key < $1.key }) {
            let file = folder.appendingPathComponent(fileName(year: year))
            var text = rows.map { line($0, calendar: calendar) }.joined(separator: "\n") + "\n"
            var coordinatorError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &coordinatorError) { url in
                do {
                    if FileManager.default.fileExists(atPath: url.path) {
                        let handle = try FileHandle(forWritingTo: url)
                        defer { try? handle.close() }
                        try handle.seekToEnd()
                        // Start on a new line if the file doesn't end with one.
                        if try handle.offset() > 0 {
                            let reader = try FileHandle(forReadingFrom: url)
                            try reader.seek(toOffset: try handle.offset() - 1)
                            let last = try reader.read(upToCount: 1)
                            try? reader.close()
                            if last != Data("\n".utf8) { text = "\n" + text }
                        }
                        try handle.write(contentsOf: Data(text.utf8))
                    } else {
                        try Data((header + "\n" + text).utf8).write(to: url, options: .atomic)
                    }
                } catch {
                    writeError = error
                }
            }
            if let error = coordinatorError ?? writeError { throw error }
        }
    }
}
