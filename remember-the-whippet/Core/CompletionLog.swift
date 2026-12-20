import Foundation

/// One completed task waiting to be added to the Completed tab of the Google Sheet.
nonisolated struct CompletionLogEntry: Codable, Equatable, Sendable {
    var taskID: UUID
    var completedAt: Date
    var name: String
    var dueDate: Date?
    var dueHasTime: Bool
    var priority: Int
    var tags: [String]
    var repeatSummary: String?
    /// Sent only after this moment, so an undone completion never reaches the log.
    var readyAt: Date

    /// Identifies the row in the Completed tab, so a row sent twice is only added once.
    var rowID: String {
        "\(taskID.uuidString)@\(Int(completedAt.timeIntervalSince1970))"
    }
}

/// Rows waiting to be sent. Kept by the app until the sheet can be reached.
nonisolated struct CompletionLogQueue: Codable, Equatable, Sendable {
    /// How long a completion can still be undone before its row is sent.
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

    mutating func remove(_ sent: [CompletionLogEntry]) {
        entries.removeAll { sent.contains($0) }
    }
}
