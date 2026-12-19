import Foundation
import SwiftData
import Testing
@testable import remember_the_whippet

struct RTMConvertTests {
    @Test func repeats() {
        #expect(RTMConvert.repeatRule("FREQ=WEEKLY;INTERVAL=2;WKST=MO", every: false)
                == RepeatRule(kind: .after, frequency: .weekly, interval: 2))
        #expect(RTMConvert.repeatRule("INTERVAL=1;FREQ=YEARLY", every: true)
                == RepeatRule(kind: .every, frequency: .yearly))
        #expect(RTMConvert.repeatRule("FREQ=WEEKLY;INTERVAL=1;BYDAY=TU,FR;WKST=MO", every: true)
                == RepeatRule(kind: .every, frequency: .weekly, weekdays: [.tuesday, .friday]))
        #expect(RTMConvert.repeatRule("FREQ=MONTHLY;INTERVAL=1;BYMONTHDAY=28", every: true)
                == RepeatRule(kind: .every, frequency: .monthly, monthDay: 28))
        #expect(RTMConvert.repeatRule("FREQ=MONTHLY;INTERVAL=1;BYDAY=-1FR", every: true)
                == RepeatRule(kind: .every, frequency: .monthly, weekdays: [.friday], setPosition: -1))
        #expect(RTMConvert.repeatRule("FREQ=DAILY;INTERVAL=200;WKST=MO", every: false)
                == RepeatRule(kind: .after, frequency: .daily, interval: 200))
        #expect(RTMConvert.repeatRule("FREQ=WEEKLY;COUNT=3", every: true) == nil)
        #expect(RTMConvert.repeatRule("FREQ=HOURLY", every: true) == nil)
        #expect(RTMConvert.repeatRule(nil, every: true) == nil)
    }

    @Test func priorities() {
        #expect(RTMConvert.priority("P1") == 1)
        #expect(RTMConvert.priority("P3") == 3)
        #expect(RTMConvert.priority("PN") == 0)
        #expect(RTMConvert.priority(nil) == 0)
    }

    @Test func dueDatesKeepTheLocalDay() {
        // Midnight on 1 July in London is 23:00 UTC the day before.
        #expect(RTMConvert.due(1_782_860_400_000, hasTime: false, calendar: Fixtures.calendar) == Fixtures.day(2026, 7, 1))
        #expect(RTMConvert.due(1_798_243_200_000, hasTime: false, calendar: Fixtures.calendar) == Fixtures.day(2026, 12, 26))
        #expect(RTMConvert.due(1_799_055_000_000, hasTime: true, calendar: Fixtures.calendar) == Fixtures.at(2027, 1, 4, 9, 30))
        #expect(RTMConvert.due(nil, hasTime: false, calendar: Fixtures.calendar) == nil)
    }

    @Test func smartListFilters() {
        #expect(RTMConvert.query(fromFilter: "(dueBefore:tomorrow AND tag:Claire)") == "((due:today OR overdue) AND tag:claire)")
        #expect(RTMConvert.query(fromFilter: "priority:1 OR isRepeating:true") == "priority:1 OR repeating")
        #expect(RTMConvert.query(fromFilter: "location:Home") == nil)
        #expect(RTMConvert.query(fromFilter: "just words") == nil)
    }

    @Test func tagColours() {
        #expect(RTMConvert.colour(background: "#206CFF", foreground: "#E0ECFF") == .blue)
        #expect(RTMConvert.colour(background: "#FFE3E3", foreground: "#CC0000") == .red)
        #expect(RTMConvert.colour(background: "#EC7000", foreground: "#FFF0E1") == .orange)
        #expect(RTMConvert.colour(background: "#006633", foreground: "#F1F5EC") == .green)
        #expect(RTMConvert.colour(background: "#E0D5F9", foreground: "#5229A3") == .purple || RTMConvert.colour(background: "#E0D5F9", foreground: "#5229A3") == .indigo)
        #expect(RTMConvert.colour(background: nil, foreground: nil) == .grey)
    }
}

@MainActor
struct RTMImporterTests {
    let container = Store.inMemory()
    var context: ModelContext { container.mainContext }
    var importer: RTMImporter { RTMImporter(context: context, calendar: Fixtures.calendar) }

    static let json = """
    {
      "lists": [{"id": "1", "name": "Inbox"}, {"id": "2", "name": "Sent"}, {"id": "3", "name": "Work"}],
      "smart_lists": [
        {"name": "Do Now!", "filter": "(dueBefore:tomorrow AND tag:now)"},
        {"name": "Near home", "filter": "location:Home"}
      ],
      "tags": [{"id": "computer", "background_color": "#206CFF", "foreground_color": "#E0ECFF"}],
      "tasks": [
        {"id": "10", "series_id": "100", "list_id": "1", "name": "Clean HR Strap", "priority": "P2",
         "date_created": 1797101204723, "date_modified": 1797101204723, "date_due": 1798243200000,
         "date_due_has_time": false, "postponed": 2, "repeat": "FREQ=WEEKLY;INTERVAL=2;WKST=MO",
         "repeat_every": false, "tags": ["quick", "Computer"]},
        {"id": "11", "series_id": "101", "list_id": "3", "name": "Write report", "priority": "PN",
         "date_created": 1797101204723, "tags": []},
        {"id": "12", "series_id": "100", "list_id": "1", "name": "Clean HR Strap", "priority": "P2",
         "date_created": 1795000000000, "date_completed": 1796000000000, "date_due": 1795900000000,
         "date_due_has_time": false, "repeat": "FREQ=WEEKLY;INTERVAL=2;WKST=MO", "repeat_every": false, "tags": ["quick"]},
        {"id": "13", "series_id": "102", "list_id": "1", "name": "Odd repeat", "priority": "P3",
         "repeat": "FREQ=WEEKLY;COUNT=3", "repeat_every": true, "tags": []}
      ],
      "notes": [
        {"series_id": "100", "title": "Tip", "content": "Rinse in cold water", "date_created": 1797101204723},
        {"series_id": "999", "title": "", "content": "Belongs to nothing imported"}
      ]
    }
    """

    private var export: RTMExport { try! RTMExport.decode(Data(Self.json.utf8)) }

    private func tasks() throws -> [TaskItem] {
        try context.fetch(FetchDescriptor<TaskItem>(sortBy: [SortDescriptor(\.rtmID)]))
    }

    @Test func importsOpenTasks() async throws {
        let report = try await importer.run(export)
        #expect(report.tasksAdded == 3)
        #expect(report.completedLeftOut == 1)
        #expect(report.unreadRepeats == ["Odd repeat"])
        #expect(report.smartListsAdded == 1)
        #expect(report.smartListsLeftOut == ["Near home"])
        #expect(report.notesAdded == 1)

        let all = try tasks()
        let strap = try #require(all.first { $0.rtmID == "10" })
        #expect(strap.name == "Clean HR Strap")
        #expect(strap.priority == 2)
        #expect(strap.due == Fixtures.day(2026, 12, 26))
        #expect(strap.postponeCount == 2)
        #expect(strap.repeatRule == RepeatRule(kind: .after, frequency: .weekly, interval: 2))
        #expect(strap.sortedTags.map(\.name) == ["computer", "quick"])
        #expect(strap.sortedTags.first?.colourName == "blue")
        #expect(strap.sortedNotes.map(\.body) == ["Tip\nRinse in cold water"])

        let report2 = try #require(all.first { $0.rtmID == "11" })
        #expect(report2.sortedTags.map(\.name) == ["work"])
        #expect(report2.due == nil)

        let odd = try #require(all.first { $0.rtmID == "13" })
        #expect(odd.repeatRule == nil)

        let smart = try context.fetch(FetchDescriptor<SmartList>())
        #expect(smart.map(\.query) == ["((due:today OR overdue) AND tag:now)"])
    }

    @Test func importingAgainAddsNothing() async throws {
        _ = try await importer.run(export)
        let again = try await importer.run(export)
        #expect(again.tasksAdded == 0)
        #expect(again.alreadyImported == 3)
        #expect(again.tagsAdded == 0)
        #expect(again.smartListsAdded == 0)
        #expect(try tasks().count == 3)
    }

    @Test func completedHistoryOnRequest() async throws {
        let report = try await importer.run(export, options: RTMImportOptions(includeCompleted: true))
        #expect(report.tasksAdded == 4)
        let done = try #require(try tasks().first { $0.rtmID == "12" })
        #expect(done.isCompleted)
        // The note goes on the open task of the series, not the completed one.
        #expect(done.sortedNotes.isEmpty)
    }

    @Test func clearingFirstReplacesEverything() async throws {
        SampleData.insert(into: context, now: Fixtures.now)
        try context.save()
        _ = try await importer.run(export, options: RTMImportOptions(replaceExisting: true))
        #expect(try tasks().allSatisfy { $0.rtmID != nil })
        #expect(try tasks().count == 3)
    }

    /// Runs against the real export if one is in the repo folder (it is never committed).
    @Test func realExportIfPresent() async throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        guard let file = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .first(where: { $0.lastPathComponent.hasPrefix("rememberthemilk_export") && $0.pathExtension == "json" }),
              let data = try? Data(contentsOf: file) else { return }
        let real = try RTMExport.decode(data)
        let report = try await importer.run(real)
        print("RTM import of the real export:\n" + report.summary)
        #expect(report.tasksAdded == real.tasks.filter { $0.dateCompleted == nil }.count)
    }
}
