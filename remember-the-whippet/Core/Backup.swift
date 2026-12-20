import Foundation

// A complete copy of the app's data, as sent to the Google Sheet and read back by Restore.
// Every stored field is here, so a restore loses nothing.

nonisolated struct BackupNote: Codable, Equatable, Sendable {
    var id: UUID
    var body: String
    var createdAt: Date
}

nonisolated struct BackupTask: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var dueDate: Date?
    var hasDueTime: Bool
    var priority: Int
    var completedAt: Date?
    var postponeCount: Int
    var createdAt: Date
    var modifiedAt: Date
    var checklist: [ChecklistItem]
    var repeatRule: RepeatRule?
    var previousOccurrenceID: UUID?
    var rtmID: String?
    var inInbox: Bool
    var inboxRowID: String?
    /// Tag names; tags themselves are in `Backup.tags`.
    var tags: [String]
    var notes: [BackupNote]
}

nonisolated struct BackupTag: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var colourName: String
    var emoji: String?
}

nonisolated struct BackupSmartList: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var query: String
    var sortOrder: Int
}

nonisolated struct Backup: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version = Backup.currentVersion
    var tasks: [BackupTask] = []
    var tags: [BackupTag] = []
    var smartLists: [BackupSmartList] = []

    /// Dates are stored as exact numbers (seconds since 2001), so a restore gives back exactly
    /// what was saved. The readable columns show dates for people and Claude.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .deferredToDate
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        return decoder
    }()
}

/// One tab's worth of rows. Every cell is text, so the sheet never turns a value into a date or a formula.
nonisolated struct SheetTable: Codable, Equatable, Sendable {
    var header: [String]
    var rows: [[String]]
}

/// Turns backup records into readable sheet rows. Each row of Tasks, Tags and Smart lists ends
/// with a JSON column holding the full record, which is what Restore reads back.
nonisolated struct SheetLayout {
    var calendar: Calendar

    static let taskHeader = ["ID", "Name", "Status", "Due", "Priority", "Tags", "Repeat", "Checklist", "Notes",
                             "Completed", "Postponed", "Created", "Modified", "JSON"]
    static let completedHeader = ["Completed", "Name", "Due", "Priority", "Tags", "Repeat", "ID"]
    static let tagHeader = ["Name", "Colour", "Emoji", "JSON"]
    static let smartListHeader = ["Name", "Query", "Order", "JSON"]

    func tasks(_ tasks: [BackupTask]) -> SheetTable {
        let sorted = tasks.sorted { (a, b) in
            if (a.completedAt == nil) != (b.completedAt == nil) { return a.completedAt == nil }
            return (a.dueDate ?? .distantFuture, a.name) < (b.dueDate ?? .distantFuture, b.name)
        }
        return SheetTable(header: Self.taskHeader, rows: sorted.map { task in
            [
                task.id.uuidString,
                task.name,
                task.inInbox ? "inbox" : (task.completedAt == nil ? "open" : "completed"),
                task.dueDate.map { stamp($0, withTime: task.hasDueTime) } ?? "",
                task.priority > 0 ? String(task.priority) : "",
                task.tags.sorted().joined(separator: " "),
                task.repeatRule?.summary ?? "",
                task.checklist.map { ($0.done ? "[x] " : "[ ] ") + $0.text }.joined(separator: "\n"),
                task.notes.sorted { $0.createdAt < $1.createdAt }.map(\.body).joined(separator: "\n---\n"),
                task.completedAt.map { stamp($0, withTime: true) } ?? "",
                task.postponeCount > 0 ? String(task.postponeCount) : "",
                stamp(task.createdAt, withTime: true),
                stamp(task.modifiedAt, withTime: true),
                json(task),
            ]
        })
    }

    func tags(_ tags: [BackupTag]) -> SheetTable {
        SheetTable(header: Self.tagHeader, rows: tags.sorted { $0.name < $1.name }.map {
            [$0.name, $0.colourName, $0.emoji ?? "", json($0)]
        })
    }

    func smartLists(_ lists: [BackupSmartList]) -> SheetTable {
        SheetTable(header: Self.smartListHeader, rows: lists.sorted { $0.sortOrder < $1.sortOrder }.map {
            [$0.name, $0.query, String($0.sortOrder), json($0)]
        })
    }

    func completed(_ entries: [CompletionLogEntry]) -> SheetTable {
        SheetTable(header: Self.completedHeader, rows: entries.map { entry in
            [
                stamp(entry.completedAt, withTime: true),
                entry.name,
                entry.dueDate.map { stamp($0, withTime: entry.dueHasTime) } ?? "",
                entry.priority > 0 ? String(entry.priority) : "",
                entry.tags.joined(separator: " "),
                entry.repeatSummary ?? "",
                entry.rowID,
            ]
        })
    }

    /// 2026-12-15 or 2026-12-15 13:42, in the phone's time zone.
    func stamp(_ date: Date, withTime: Bool) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        return withTime ? day + String(format: " %02d:%02d", c.hour ?? 0, c.minute ?? 0) : day
    }

    private func json<T: Encodable>(_ value: T) -> String {
        (try? Backup.encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// Reads the JSON column of a restored tab back into records. Rows that can't be read are skipped and counted.
    static func records<T: Decodable>(_ type: T.Type, from json: [String]) -> (records: [T], skipped: Int) {
        var records: [T] = []
        var skipped = 0
        for text in json where !text.isEmpty {
            if let value = try? Backup.decoder.decode(T.self, from: Data(text.utf8)) {
                records.append(value)
            } else {
                skipped += 1
            }
        }
        return (records, skipped)
    }
}

/// What the app sends on each sync.
nonisolated struct SyncRequest: Encodable, Sendable {
    var key: String
    var action = "sync"
    var app: String
    var syncedAt: String
    var tasks: SheetTable
    var completed: SheetTable
    var tags: SheetTable
    var smartLists: SheetTable
}
