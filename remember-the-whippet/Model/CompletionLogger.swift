import Foundation
import Observation

/// Writes each completed task to a CSV file in a folder I pick in iCloud Drive.
///
/// The folder and the rows still waiting are kept on this device. A row is written only
/// after the Undo window; if the folder can't be reached, rows wait and are written later.
/// Completions before a folder is chosen are not logged.
@MainActor
@Observable
final class CompletionLogger {
    private let defaults: UserDefaults
    private let calendar: Calendar
    private static let folderKey = "completionLog.folderBookmark"
    private static let queueKey = "completionLog.queue"

    private(set) var folderName: String?
    private(set) var waiting: Int = 0
    private(set) var lastError: String?
    private var queue = CompletionLogQueue()
    private var flushTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, calendar: Calendar = RTWCalendar.make()) {
        self.defaults = defaults
        self.calendar = calendar
        if let data = defaults.data(forKey: Self.queueKey),
           let saved = try? JSONDecoder().decode(CompletionLogQueue.self, from: data) {
            queue = saved
        }
        folderName = resolveFolder()?.lastPathComponent
        waiting = queue.entries.count
    }

    var isOn: Bool { folderName != nil }

    func currentFileName(now: Date = .now) -> String {
        CompletionLogCSV.fileName(year: calendar.component(.year, from: now))
    }

    // MARK: - Folder

    /// Remembers a folder the person picked. Its access lasts across restarts through a bookmark.
    func chooseFolder(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try url.bookmarkData(options: Self.bookmarkOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(data, forKey: Self.folderKey)
            folderName = url.lastPathComponent
            lastError = nil
            flush()
        } catch {
            lastError = "Couldn't keep access to that folder: \(error.localizedDescription)"
        }
    }

    /// Stops logging. Rows still waiting are dropped.
    func stop() {
        defaults.removeObject(forKey: Self.folderKey)
        folderName = nil
        queue = CompletionLogQueue()
        save()
    }

    private static var bookmarkOptions: URL.BookmarkCreationOptions {
        #if os(macOS)
        [.withSecurityScope]
        #else
        []
        #endif
    }

    private func resolveFolder() -> URL? {
        guard let data = defaults.data(forKey: Self.folderKey) else { return nil }
        var stale = false
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
        #else
        let options: URL.BookmarkResolutionOptions = []
        #endif
        guard let url = try? URL(resolvingBookmarkData: data, options: options, relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale, let fresh = try? url.bookmarkData(options: Self.bookmarkOptions, includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: Self.folderKey)
        }
        return url
    }

    // MARK: - Rows

    func record(_ task: TaskItem, now: Date = .now) {
        guard isOn, let completedAt = task.completedAt else { return }
        queue.add(CompletionLogEntry(
            taskID: task.id,
            completedAt: completedAt,
            name: task.name,
            dueDate: task.dueDate,
            dueHasTime: task.hasDueTime,
            priority: task.priority,
            tags: task.sortedTags.map(\.name),
            repeatSummary: task.repeatRule?.summary,
            readyAt: now.addingTimeInterval(CompletionLogQueue.undoWindow)))
        save()
        scheduleFlush()
    }

    func cancel(_ task: TaskItem) {
        queue.cancel(taskID: task.id)
        save()
    }

    /// Writes every row whose Undo window has passed. Safe to call often.
    func flush(now: Date = .now) {
        let ready = queue.ready(at: now)
        guard !ready.isEmpty, let folder = resolveFolder() else { return }
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        do {
            try CompletionLogCSV.append(ready, to: folder, calendar: calendar)
            queue.remove(ready)
            lastError = nil
        } catch {
            lastError = "Couldn't write to the log folder yet. \(ready.count) waiting."
        }
        save()
        // After a failed write, wait for the next completion or the app coming back to the front.
        if lastError == nil, !queue.entries.isEmpty { scheduleFlush() }
    }

    private func scheduleFlush() {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(CompletionLogQueue.undoWindow + 1))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func save() {
        waiting = queue.entries.count
        if let data = try? JSONEncoder().encode(queue) {
            defaults.set(data, forKey: Self.queueKey)
        }
    }
}
