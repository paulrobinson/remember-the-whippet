import Foundation
import SwiftData
import Testing
@testable import remember_the_whippet

/// Stands in for the Apps Script: records what the app sends and answers each action.
final class FakeSheet: SheetTransport, @unchecked Sendable {
    var sent: [[String: Any]] = []
    var inboxRows: [[String: String]] = []
    var stored: [String: [String]] = ["tasks": [], "tags": [], "smartLists": []]
    var failNext = false

    func send(_ body: Data) async throws -> Data {
        let request = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        sent.append(request)
        if failNext {
            failNext = false
            throw URLError(.notConnectedToInternet)
        }
        let reply: [String: Any]
        switch request["action"] as? String {
        case "sync":
            // Keep the JSON column, as the script does, so a restore can read it back.
            for (name, key) in [("tasks", "tasks"), ("tags", "tags"), ("smartLists", "smartLists")] {
                let table = request[key] as! [String: Any]
                let rows = table["rows"] as! [[String]]
                stored[name] = rows.map { $0.last ?? "" }
            }
            reply = ["ok": true]
        case "inbox": reply = ["ok": true, "rows": inboxRows]
        case "ack": reply = ["ok": true]
        case "restore": reply = ["ok": true, "tasks": stored["tasks"]!, "tags": stored["tags"]!, "smartLists": stored["smartLists"]!]
        default: reply = ["ok": false, "error": "Unknown action"]
        }
        return try JSONSerialization.data(withJSONObject: reply)
    }

    func requests(_ action: String) -> [[String: Any]] {
        sent.filter { $0["action"] as? String == action }
    }
}

@MainActor
struct SheetSyncTests {
    let container = Store.inMemory()
    let fake = FakeSheet()
    var context: ModelContext { container.mainContext }
    var actions: TaskActions { TaskActions(context: context, calendar: Fixtures.calendar) }

    private func makeSync() throws -> SheetSync {
        let defaults = try #require(UserDefaults(suiteName: "rtw-sheet-tests-\(UUID().uuidString)"))
        let sync = SheetSync(defaults: defaults, calendar: Fixtures.calendar, keyAccount: "test", transport: fake)
        sync.attach(context)
        return sync
    }

    @Test func syncSendsEveryTaskWithReadableColumns() async throws {
        let sync = try makeSync()
        let task = try #require(actions.add(line: "Pay window cleaner ^25 dec !2 #home *every month", now: Fixtures.now))
        actions.addChecklistItem("Check invoice", to: task)
        actions.addNote("Bank transfer", to: task, now: Fixtures.now)
        try context.save()

        #expect(await sync.syncNow(now: Fixtures.now))
        let request = try #require(fake.requests("sync").first)
        let tasks = request["tasks"] as! [String: Any]
        #expect(tasks["header"] as! [String] == SheetLayout.taskHeader)
        let row = (tasks["rows"] as! [[String]])[0]
        #expect(Array(row[1...8]) == ["Pay window cleaner", "open", "2026-12-25", "2", "home", "Every month",
                                      "[ ] Check invoice", "Bank transfer"])
        #expect(sync.lastSync == Fixtures.now)
        #expect(sync.lastError == nil)
    }

    @Test func completionsWaitForTheUndoWindow() async throws {
        let sync = try makeSync()
        let actions = TaskActions(context: context, calendar: Fixtures.calendar, log: sync)
        let kept = try #require(actions.add(line: "Fix shed door", now: Fixtures.now))
        let undone = try #require(actions.add(line: "Buy dog food", now: Fixtures.now))
        actions.complete(kept, now: Fixtures.now)
        actions.complete(undone, now: Fixtures.now)
        actions.uncomplete(undone, now: Fixtures.now)
        #expect(sync.waiting == 1)

        await sync.syncNow(now: Fixtures.now)
        let early = (fake.requests("sync").last!["completed"] as! [String: Any])["rows"] as! [[String]]
        #expect(early.isEmpty)

        await sync.syncNow(now: Fixtures.now.addingTimeInterval(CompletionLogQueue.undoWindow + 1))
        let rows = (fake.requests("sync").last!["completed"] as! [String: Any])["rows"] as! [[String]]
        #expect(rows.map { $0[1] } == ["Fix shed door"])
        #expect(sync.waiting == 0)
    }

    @Test func failedSyncKeepsCompletionsForNextTime() async throws {
        let sync = try makeSync()
        let actions = TaskActions(context: context, calendar: Fixtures.calendar, log: sync)
        let task = try #require(actions.add(line: "Fix shed door", now: Fixtures.now))
        actions.complete(task, now: Fixtures.now)
        let later = Fixtures.now.addingTimeInterval(60)

        fake.failNext = true
        #expect(await sync.syncNow(now: later) == false)
        #expect(sync.waiting == 1)
        #expect(sync.lastError != nil)

        #expect(await sync.syncNow(now: later))
        #expect(sync.waiting == 0)
    }

    @Test func inboxRowsBecomeInboxTasksOnce() async throws {
        let sync = try makeSync()
        fake.inboxRows = [["id": "row-1", "line": "Feed the dog ^today *after 1 day"],
                          ["id": "row-2", "line": "Book the dentist"]]
        #expect(await sync.collectInbox(now: Fixtures.now) == 2)

        let all = try context.fetch(FetchDescriptor<TaskItem>())
        #expect(all.count == 2)
        #expect(all.allSatisfy { $0.inInbox })
        let dog = try #require(all.first { $0.inboxRowID == "row-1" })
        #expect(dog.name == "Feed the dog")
        #expect(dog.due == Fixtures.day(2026, 12, 19))
        #expect(dog.repeatRule == RepeatRule(kind: .after, frequency: .daily))
        let ack = try #require(fake.requests("ack").first)
        #expect(ack["ids"] as! [String] == ["row-1", "row-2"])

        // The script hands the same rows back if the ack was lost: no duplicates.
        #expect(await sync.collectInbox(now: Fixtures.now) == 0)
        #expect(try context.fetch(FetchDescriptor<TaskItem>()).count == 2)

        actions.confirmAll(all)
        #expect(all.allSatisfy { !$0.inInbox })
    }

    @Test func restoreBringsEverythingBack() async throws {
        let sync = try makeSync()
        SampleData.insert(into: context, now: Fixtures.now)
        let window = try #require(try context.fetch(FetchDescriptor<TaskItem>()).first { $0.name == "Pay window cleaner" })
        actions.complete(window, now: Fixtures.now)
        try context.save()
        let before = try BackupMapper.snapshot(context)

        await sync.syncNow(now: Fixtures.now)
        try BackupMapper.restore(Backup(), into: context)
        #expect(try context.fetch(FetchDescriptor<TaskItem>()).isEmpty)

        let summary = try await sync.restore()
        #expect(summary.tasks == before.tasks.count)
        #expect(summary.skipped == 0)
        let after = try BackupMapper.snapshot(context)
        #expect(Set(after.tasks.map(\.id)) == Set(before.tasks.map(\.id)))
        for task in before.tasks {
            let restored = try #require(after.tasks.first { $0.id == task.id })
            #expect(restored == task)
        }
        #expect(Set(after.tags.map(\.name)) == Set(before.tags.map(\.name)))
        #expect(after.smartLists.count == before.smartLists.count)
    }

    @Test func notSetUpDoesNothing() async throws {
        let defaults = try #require(UserDefaults(suiteName: "rtw-sheet-tests-\(UUID().uuidString)"))
        let sync = SheetSync(defaults: defaults, calendar: Fixtures.calendar, keyAccount: "absent-\(UUID().uuidString)")
        sync.attach(context)
        #expect(!sync.isSetUp)
        #expect(await sync.syncNow() == false)
        #expect(await sync.collectInbox() == 0)
    }
}
