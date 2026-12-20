import Foundation
import Observation
import SwiftData

/// Something that hears about completions, so it can log them once the Undo window has passed.
@MainActor
protocol CompletionRecording: AnyObject {
    func record(_ task: TaskItem, now: Date)
    func cancel(_ task: TaskItem)
}

/// Sends a request body to the sheet's Apps Script and returns the reply. Swapped out in tests.
protocol SheetTransport: Sendable {
    func send(_ body: Data) async throws -> Data
}

struct URLSessionSheetTransport: SheetTransport {
    var url: URL

    func send(_ body: Data) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        // Apps Script answers a POST with a redirect to the result, which URLSession follows with a GET.
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SheetSync.SyncError.server("The sheet answered with HTTP \(http.statusCode).")
        }
        return data
    }
}

/// Keeps the Google Sheet in Tilly's Drive up to date with everything in the app, sends completed
/// tasks to its Completed tab, collects tasks Claude adds to its Inbox tab, and restores from it.
@MainActor
@Observable
final class SheetSync: CompletionRecording {
    enum SyncError: Error, Equatable, LocalizedError {
        case notSetUp
        case wrongKey
        case server(String)
        case unreadableReply

        var errorDescription: String? {
            switch self {
            case .notSetUp: "Add the sheet's web address and key in Settings."
            case .wrongKey: "The sheet didn't accept the key."
            case .server(let message): message
            case .unreadableReply: "The sheet's reply couldn't be read. Check the web address."
            }
        }
    }

    /// How long to wait after a change before syncing, so a burst of edits is one sync.
    static let debounce: Duration = .seconds(10)

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let keyAccount: String
    private let transportOverride: (any SheetTransport)?
    private var context: ModelContext?
    private var queue = CompletionLogQueue()
    private var pendingSync: Task<Void, Never>?
    private var syncing = false
    private var syncAgain = false

    private(set) var webAddress: String
    private(set) var hasKey: Bool
    private(set) var lastSync: Date?
    private(set) var lastError: String?
    private(set) var waiting = 0
    private(set) var isBusy = false

    private static let addressKey = "sheet.webAddress"
    private static let lastSyncKey = "sheet.lastSync"
    private static let queueKey = "sheet.completionQueue"

    init(defaults: UserDefaults = .standard, calendar: Calendar = RTWCalendar.make(),
         keyAccount: String = "sheet.key", transport: (any SheetTransport)? = nil) {
        self.defaults = defaults
        self.calendar = calendar
        self.keyAccount = keyAccount
        self.transportOverride = transport
        webAddress = defaults.string(forKey: Self.addressKey) ?? ""
        hasKey = transport != nil || Keychain.read(keyAccount) != nil
        lastSync = defaults.object(forKey: Self.lastSyncKey) as? Date
        if let data = defaults.data(forKey: Self.queueKey),
           let saved = try? JSONDecoder().decode(CompletionLogQueue.self, from: data) {
            queue = saved
        }
        waiting = queue.entries.count
    }

    var isSetUp: Bool { transport != nil && hasKey }

    /// The store to sync. Set once when the app starts.
    func attach(_ context: ModelContext) {
        self.context = context
    }

    func setWebAddress(_ text: String) {
        webAddress = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(webAddress, forKey: Self.addressKey)
    }

    func setKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.write(trimmed.isEmpty ? nil : trimmed, for: keyAccount)
        hasKey = !trimmed.isEmpty
    }

    private var transport: (any SheetTransport)? {
        if let transportOverride { return transportOverride }
        guard let url = URL(string: webAddress), url.scheme == "https" else { return nil }
        return URLSessionSheetTransport(url: url)
    }

    private var key: String {
        transportOverride != nil ? "test" : (Keychain.read(keyAccount) ?? "")
    }

    // MARK: - Completions

    func record(_ task: TaskItem, now: Date = .now) {
        guard let completedAt = task.completedAt else { return }
        queue.add(CompletionLogEntry(
            taskID: task.id, completedAt: completedAt, name: task.name,
            dueDate: task.dueDate, dueHasTime: task.hasDueTime, priority: task.priority,
            tags: task.sortedTags.map(\.name), repeatSummary: task.repeatRule?.summary,
            readyAt: now.addingTimeInterval(CompletionLogQueue.undoWindow)))
        saveQueue()
    }

    func cancel(_ task: TaskItem) {
        queue.cancel(taskID: task.id)
        saveQueue()
    }

    private func saveQueue() {
        waiting = queue.entries.count
        if let data = try? JSONEncoder().encode(queue) {
            defaults.set(data, forKey: Self.queueKey)
        }
    }

    // MARK: - Syncing

    /// Call after any change: syncs once things have been quiet for a few seconds.
    func scheduleSync() {
        guard isSetUp else { return }
        pendingSync?.cancel()
        pendingSync = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// Sends a full copy of everything, plus completions whose Undo window has passed.
    @discardableResult
    func syncNow(now: Date = .now) async -> Bool {
        guard let context, let transport, hasKey else { return false }
        if syncing {
            syncAgain = true
            return false
        }
        syncing = true
        isBusy = true
        defer {
            syncing = false
            isBusy = false
        }
        do {
            let backup = try BackupMapper.snapshot(context)
            let ready = queue.ready(at: now)
            let layout = SheetLayout(calendar: calendar)
            let request = SyncRequest(
                key: key, app: Self.appVersion, syncedAt: layout.stamp(now, withTime: true),
                tasks: layout.tasks(backup.tasks), completed: layout.completed(ready),
                tags: layout.tags(backup.tags), smartLists: layout.smartLists(backup.smartLists))
            let reply = try await call(request, transport: transport)
            try check(reply)
            queue.remove(ready)
            saveQueue()
            lastSync = now
            defaults.set(now, forKey: Self.lastSyncKey)
            lastError = nil
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
        // Completions still inside their Undo window go on the next sync.
        if syncAgain || !queue.entries.isEmpty {
            syncAgain = false
            scheduleSync()
        }
        return true
    }

    // MARK: - Inbox

    /// Collects new rows from the Inbox tab as Inbox tasks, then marks them collected in the sheet.
    @discardableResult
    func collectInbox(now: Date = .now) async -> Int {
        guard let context, let transport, hasKey else { return 0 }
        do {
            let reply = try await call(SimpleRequest(key: key, action: "inbox"), transport: transport)
            try check(reply)
            let rows = (try? JSONDecoder().decode(InboxReply.self, from: reply).rows) ?? []
            guard !rows.isEmpty else { return 0 }

            let known = Set(try context.fetch(FetchDescriptor<TaskItem>()).compactMap(\.inboxRowID))
            let actions = TaskActions(context: context, calendar: calendar)
            var added = 0
            for row in rows where !known.contains(row.id) {
                // Dates like ^tomorrow count from when Claude added the row, not from now.
                let addedAt = Self.addedTime(row.added, calendar: calendar).map { min($0, now) } ?? now
                guard let task = actions.add(line: row.line, now: addedAt) else { continue }
                if task.due == nil {
                    // A line with no due date is due on the day Claude added it.
                    task.due = DueDate(date: calendar.startOfDay(for: addedAt), hasTime: false)
                }
                task.inInbox = true
                task.inboxRowID = row.id
                added += 1
            }
            try context.save()
            let ack = try await call(AckRequest(key: key, ids: rows.map(\.id)), transport: transport)
            try check(ack)
            lastError = nil
            return added
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return 0
        }
    }

    /// Pull to refresh: collect the Inbox, then sync.
    func refresh() async {
        await collectInbox()
        await syncNow()
    }

    // MARK: - Restore

    struct RestoreSummary: Equatable {
        var tasks: Int
        var tags: Int
        var smartLists: Int
        var skipped: Int
    }

    /// Reads the sheet's copy and rebuilds the app from it. The caller asks first.
    func restore() async throws -> RestoreSummary {
        guard let context, let transport, hasKey else { throw SyncError.notSetUp }
        let reply = try await call(SimpleRequest(key: key, action: "restore"), transport: transport)
        try check(reply)
        guard let stored = try? JSONDecoder().decode(RestoreReply.self, from: reply) else {
            throw SyncError.unreadableReply
        }
        let tasks = SheetLayout.records(BackupTask.self, from: stored.tasks)
        let tags = SheetLayout.records(BackupTag.self, from: stored.tags)
        let lists = SheetLayout.records(BackupSmartList.self, from: stored.smartLists)
        guard !tasks.records.isEmpty || stored.tasks.isEmpty else { throw SyncError.unreadableReply }
        try BackupMapper.restore(Backup(tasks: tasks.records, tags: tags.records, smartLists: lists.records), into: context)
        return RestoreSummary(tasks: tasks.records.count, tags: tags.records.count,
                              smartLists: lists.records.count, skipped: tasks.skipped + tags.skipped + lists.skipped)
    }

    // MARK: - Talking to the script

    private struct SimpleRequest: Encodable {
        var key: String
        var action: String
    }

    private struct AckRequest: Encodable {
        var key: String
        var action = "ack"
        var ids: [String]
    }

    private struct Reply: Decodable {
        var ok: Bool
        var error: String?
    }

    struct InboxRow: Decodable, Equatable {
        var id: String
        var line: String
        /// When Claude added the row: an ISO 8601 time, or the sheet's "yyyy-MM-dd HH:mm" text in UK time.
        /// Missing from scripts deployed before this was added.
        var added: String?
    }

    /// Reads an Inbox row's Added time. Nil when it's missing or can't be read.
    nonisolated static func addedTime(_ text: String?, calendar: Calendar) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private struct InboxReply: Decodable {
        var rows: [InboxRow]
    }

    private struct RestoreReply: Decodable {
        var tasks: [String]
        var tags: [String]
        var smartLists: [String]
    }

    private func call<T: Encodable>(_ request: T, transport: any SheetTransport) async throws -> Data {
        try await transport.send(try JSONEncoder().encode(request))
    }

    private func check(_ data: Data) throws {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw SyncError.unreadableReply }
        guard reply.ok else {
            if reply.error == "Wrong key" { throw SyncError.wrongKey }
            throw SyncError.server(reply.error ?? "The sheet reported a problem.")
        }
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let name = Store.isPreviewApp ? "RTW Preview" : "RTW"
        return "\(name) \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}
