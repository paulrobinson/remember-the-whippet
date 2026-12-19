import Foundation
import SwiftData

// One-off importer for a Remember The Milk JSON export
// (RTM: Settings > Account > Export > Download Export).

// MARK: - The parts of the export the importer reads

nonisolated struct RTMExport: Decodable, Sendable {
    var lists: [RTMList] = []
    var smartLists: [RTMSmartList] = []
    var tasks: [RTMTask] = []
    var tags: [RTMTag] = []
    var notes: [RTMNote] = []

    enum CodingKeys: String, CodingKey {
        case lists, smartLists = "smart_lists", tasks, tags, notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lists = try c.decodeIfPresent([RTMList].self, forKey: .lists) ?? []
        smartLists = try c.decodeIfPresent([RTMSmartList].self, forKey: .smartLists) ?? []
        tasks = try c.decodeIfPresent([RTMTask].self, forKey: .tasks) ?? []
        tags = try c.decodeIfPresent([RTMTag].self, forKey: .tags) ?? []
        notes = try c.decodeIfPresent([RTMNote].self, forKey: .notes) ?? []
    }

    static func decode(_ data: Data) throws -> RTMExport {
        try JSONDecoder().decode(RTMExport.self, from: data)
    }
}

nonisolated struct RTMList: Decodable, Sendable {
    var id: String
    var name: String
}

nonisolated struct RTMSmartList: Decodable, Sendable {
    var name: String
    var filter: String?
}

nonisolated struct RTMTag: Decodable, Sendable {
    var id: String
    var backgroundColor: String?
    var foregroundColor: String?

    enum CodingKeys: String, CodingKey {
        case id, backgroundColor = "background_color", foregroundColor = "foreground_color"
    }
}

nonisolated struct RTMNote: Decodable, Sendable {
    var seriesID: String
    var title: String?
    var content: String?
    var dateCreated: Double?

    enum CodingKeys: String, CodingKey {
        case seriesID = "series_id", title, content, dateCreated = "date_created"
    }
}

nonisolated struct RTMTask: Decodable, Sendable {
    var id: String
    var seriesID: String?
    var listID: String?
    var name: String
    var priority: String?
    var dateCreated: Double?
    var dateModified: Double?
    var dateDue: Double?
    var dateDueHasTime: Bool?
    var dateCompleted: Double?
    var postponed: Int?
    var repeatRule: String?
    var repeatEvery: Bool?
    var tags: [String]?

    enum CodingKeys: String, CodingKey {
        case id, seriesID = "series_id", listID = "list_id", name, priority
        case dateCreated = "date_created", dateModified = "date_modified", dateDue = "date_due"
        case dateDueHasTime = "date_due_has_time", dateCompleted = "date_completed"
        case postponed, repeatRule = "repeat", repeatEvery = "repeat_every", tags
    }
}

// MARK: - Converting RTM values

nonisolated enum RTMConvert {
    static func date(_ milliseconds: Double?) -> Date? {
        milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    /// RTM stores a date-only due date as midnight in my time zone; RTW keeps the start of that day.
    static func due(_ milliseconds: Double?, hasTime: Bool, calendar: Calendar) -> DueDate? {
        guard let date = date(milliseconds) else { return nil }
        return hasTime ? DueDate(date: date, hasTime: true) : DueDate(date: calendar.startOfDay(for: date), hasTime: false)
    }

    /// "P1", "P2", "P3" or "PN" (none).
    static func priority(_ value: String?) -> Int {
        switch value {
        case "P1": 1
        case "P2": 2
        case "P3": 3
        default: 0
        }
    }

    /// Reads RTM's iCalendar-style rule, e.g. "FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,FR;WKST=MO".
    /// `every` is RTM's repeat_every flag: true for a fixed schedule, false for "after".
    /// Returns nil for a rule RTW can't represent.
    static func repeatRule(_ text: String?, every: Bool) -> RepeatRule? {
        guard let text, !text.isEmpty else { return nil }
        var parts: [String: String] = [:]
        for piece in text.split(separator: ";") {
            let pair = piece.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { return nil }
            parts[pair[0].uppercased()] = pair[1].uppercased()
        }
        let frequency: RepeatRule.Frequency
        switch parts["FREQ"] {
        case "DAILY": frequency = .daily
        case "WEEKLY": frequency = .weekly
        case "MONTHLY": frequency = .monthly
        case "YEARLY": frequency = .yearly
        default: return nil
        }
        let interval = Int(parts["INTERVAL"] ?? "1") ?? 0
        guard interval >= 1 else { return nil }
        let known: Set<String> = ["FREQ", "INTERVAL", "WKST", "BYDAY", "BYMONTHDAY", "BYSETPOS"]
        guard Set(parts.keys).isSubset(of: known) else { return nil }

        var rule = RepeatRule(kind: every ? .every : .after, frequency: frequency, interval: interval)
        guard every else {
            // "after" rules are a plain amount of time; anything more specific can't be kept.
            return parts["BYDAY"] == nil && parts["BYMONTHDAY"] == nil ? rule : nil
        }

        if let byDay = parts["BYDAY"] {
            var position: Int?
            var days: [Weekday] = []
            for item in byDay.split(separator: ",").map(String.init) {
                let code = String(item.suffix(2))
                guard let day = weekday(code) else { return nil }
                let prefix = item.dropLast(2)
                if !prefix.isEmpty {
                    guard let n = Int(prefix) else { return nil }
                    position = n
                }
                days.append(day)
            }
            if let setPos = parts["BYSETPOS"] { position = Int(setPos) }
            switch frequency {
            case .weekly:
                guard position == nil else { return nil }
                rule.weekdays = days
            case .monthly:
                guard let position, days.count == 1, (1...4).contains(position) || position == -1 else { return nil }
                rule.weekdays = days
                rule.setPosition = position
            default:
                return nil
            }
        }
        if let monthDay = parts["BYMONTHDAY"] {
            guard frequency == .monthly, rule.weekdays.isEmpty, let day = Int(monthDay), (1...31).contains(day) else { return nil }
            rule.monthDay = day
        }
        return rule
    }

    private static func weekday(_ code: String) -> Weekday? {
        switch code {
        case "MO": .monday
        case "TU": .tuesday
        case "WE": .wednesday
        case "TH": .thursday
        case "FR": .friday
        case "SA": .saturday
        case "SU": .sunday
        default: nil
        }
    }

    /// Turns an RTM smart list filter into RTW's query language, or nil if any part isn't understood.
    static func query(fromFilter filter: String) -> String? {
        var output: [String] = []
        var index = filter.startIndex
        while index < filter.endIndex {
            let character = filter[index]
            if character.isWhitespace {
                index = filter.index(after: index)
                continue
            }
            if character == "(" || character == ")" {
                output.append(String(character))
                index = filter.index(after: index)
                continue
            }
            // Read one word, keeping a quoted value together.
            var word = ""
            var inQuotes = false
            while index < filter.endIndex {
                let c = filter[index]
                if c == "\"" { inQuotes.toggle() }
                if !inQuotes && (c.isWhitespace || c == "(" || c == ")") { break }
                word.append(c)
                index = filter.index(after: index)
            }
            guard let translated = translate(word) else { return nil }
            output.append(translated)
        }
        return output.joined(separator: " ")
            .replacingOccurrences(of: "( ", with: "(")
            .replacingOccurrences(of: " )", with: ")")
    }

    private static func translate(_ word: String) -> String? {
        switch word.uppercased() {
        case "AND", "OR", "NOT": return word.uppercased()
        default: break
        }
        guard let colon = word.firstIndex(of: ":") else { return nil }
        let key = word[..<colon].lowercased()
        let value = word[word.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: "\"")).lowercased()
        switch (key, value) {
        case ("duebefore", "tomorrow"): return "(due:today OR overdue)"
        case ("duebefore", "today"): return "overdue"
        case ("due", "today"), ("due", "tomorrow"), ("due", "yesterday"): return "due:\(value)"
        case ("due", "never"): return "due:none"
        case ("tag", _) where !value.isEmpty: return "tag:\(value)"
        case ("priority", "1"), ("priority", "2"), ("priority", "3"): return "priority:\(value)"
        case ("priority", "none"): return "priority:none"
        case ("isrepeating", "true"): return "repeating"
        case ("status", "completed"): return "completed"
        case ("hasnotes", "true"): return "has:notes"
        default: return nil
        }
    }

    /// The palette colour nearest to an RTM tag's colours. RTM tags are either a strong
    /// background with pale text or a pale background with strong text; the stronger one counts.
    static func colour(background: String?, foreground: String?) -> PaletteColour {
        let candidates = [background, foreground].compactMap { $0.flatMap(rgb) }
        guard let strongest = candidates.max(by: { saturation($0) < saturation($1) }), saturation(strongest) > 0.15 else {
            return .grey
        }
        return PaletteColour.allCases.filter { $0 != .grey }.min { distance($0, strongest) < distance($1, strongest) } ?? .grey
    }

    private typealias RGB = (r: Double, g: Double, b: Double)

    private static func rgb(_ hex: String) -> RGB? {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    private static func saturation(_ c: RGB) -> Double {
        let high = max(c.r, c.g, c.b), low = min(c.r, c.g, c.b)
        return high == 0 ? 0 : (high - low) / high
    }

    private static func distance(_ colour: PaletteColour, _ c: RGB) -> Double {
        let p = colour.hex
        let r = Double((p >> 16) & 0xFF) / 255, g = Double((p >> 8) & 0xFF) / 255, b = Double(p & 0xFF) / 255
        return (r - c.r) * (r - c.r) * 2 + (g - c.g) * (g - c.g) * 4 + (b - c.b) * (b - c.b) * 3
    }
}

// MARK: - The import itself

nonisolated struct RTMImportOptions: Sendable {
    /// Also bring in tasks already completed in RTM.
    var includeCompleted = false
    /// Delete every task, tag, note and smart list first.
    var replaceExisting = false
}

nonisolated struct RTMImportReport: Equatable, Sendable {
    var tasksAdded = 0
    var alreadyImported = 0
    var completedLeftOut = 0
    var tagsAdded = 0
    var notesAdded = 0
    var smartListsAdded = 0
    /// Open tasks whose repeat RTW can't represent; they come in without a repeat.
    var unreadRepeats: [String] = []
    /// Smart lists whose filter couldn't be translated.
    var smartListsLeftOut: [String] = []

    var summary: String {
        var lines = ["\(tasksAdded) tasks added."]
        if alreadyImported > 0 { lines.append("\(alreadyImported) were already here and were left alone.") }
        if completedLeftOut > 0 { lines.append("\(completedLeftOut) completed tasks left out.") }
        lines.append("\(tagsAdded) tags, \(notesAdded) notes and \(smartListsAdded) smart lists added.")
        if !unreadRepeats.isEmpty {
            lines.append("Repeats not understood, imported without a repeat: " + unreadRepeats.joined(separator: ", ") + ".")
        }
        if !smartListsLeftOut.isEmpty {
            lines.append("Smart lists left out: " + smartListsLeftOut.joined(separator: ", ") + ".")
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
struct RTMImporter {
    var context: ModelContext
    var calendar: Calendar = RTWCalendar.make()

    /// RTM's own lists, which don't become tags.
    static let systemLists: Set<String> = ["inbox", "sent", "all tasks"]

    func run(_ export: RTMExport, options: RTMImportOptions = RTMImportOptions()) async throws -> RTMImportReport {
        var report = RTMImportReport()

        if options.replaceExisting {
            try context.delete(model: TaskItem.self)
            try context.delete(model: Note.self)
            try context.delete(model: Tag.self)
            try context.delete(model: SmartList.self)
            try context.save()
        }

        // Tags: reuse existing ones by name, otherwise create them with RTM's colour.
        var tagsByName: [String: Tag] = [:]
        for tag in try context.fetch(FetchDescriptor<Tag>()) { tagsByName[tag.name] = tag }
        let rtmTagColours = Dictionary(export.tags.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        func tag(named raw: String) -> Tag {
            let name = raw.lowercased()
            if let existing = tagsByName[name] { return existing }
            let rtm = rtmTagColours[name]
            let colour = RTMConvert.colour(background: rtm?.backgroundColor, foreground: rtm?.foregroundColor)
            let new = Tag(name: name, colourName: colour.rawValue)
            context.insert(new)
            tagsByName[name] = new
            report.tagsAdded += 1
            return new
        }

        // Each RTM list, apart from RTM's own, becomes a tag.
        var listTagNames: [String: String] = [:]
        for list in export.lists where !Self.systemLists.contains(list.name.lowercased()) {
            listTagNames[list.id] = list.name.lowercased()
        }

        let alreadyHere = Set(try context.fetch(FetchDescriptor<TaskItem>()).compactMap(\.rtmID))
        let wanted = export.tasks.filter { options.includeCompleted || $0.dateCompleted == nil }
        report.completedLeftOut = export.tasks.count - wanted.count

        // Notes belong to a series in RTM; they go on the series' open task, or its latest one.
        var noteOwner: [String: TaskItem] = [:]

        for (offset, rtm) in wanted.enumerated() {
            if alreadyHere.contains(rtm.id) {
                report.alreadyImported += 1
                continue
            }
            let task = TaskItem(name: rtm.name)
            task.rtmID = rtm.id
            task.priority = RTMConvert.priority(rtm.priority)
            task.due = RTMConvert.due(rtm.dateDue, hasTime: rtm.dateDueHasTime ?? false, calendar: calendar)
            task.completedAt = RTMConvert.date(rtm.dateCompleted)
            task.postponeCount = rtm.postponed ?? 0
            let created = RTMConvert.date(rtm.dateCreated) ?? .now
            task.createdAt = created
            task.modifiedAt = RTMConvert.date(rtm.dateModified) ?? created
            if let text = rtm.repeatRule, !text.isEmpty {
                if let rule = RTMConvert.repeatRule(text, every: rtm.repeatEvery ?? false) {
                    task.repeatRule = rule
                } else if rtm.dateCompleted == nil {
                    report.unreadRepeats.append(rtm.name)
                }
            }
            context.insert(task)

            var names = (rtm.tags ?? []).map { $0.lowercased() }
            if let listID = rtm.listID, let listTag = listTagNames[listID] { names.append(listTag) }
            task.tags = Array(Set(names)).sorted().map(tag(named:))

            if let series = rtm.seriesID {
                if let current = noteOwner[series] {
                    let currentIsOpen = current.completedAt == nil
                    let newIsOpen = task.completedAt == nil
                    if (newIsOpen && !currentIsOpen) || (newIsOpen == currentIsOpen && task.createdAt > current.createdAt) {
                        noteOwner[series] = task
                    }
                } else {
                    noteOwner[series] = task
                }
            }
            report.tasksAdded += 1

            if offset % 500 == 499 {
                try context.save()
                await Task.yield()
            }
        }

        for rtmNote in export.notes {
            guard let owner = noteOwner[rtmNote.seriesID] else { continue }
            let title = rtmNote.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let content = rtmNote.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let body = [title, content].filter { !$0.isEmpty }.joined(separator: "\n")
            guard !body.isEmpty else { continue }
            let note = Note(body: body, createdAt: RTMConvert.date(rtmNote.dateCreated) ?? .now)
            context.insert(note)
            note.task = owner
            report.notesAdded += 1
        }

        let existingLists = Set(try context.fetch(FetchDescriptor<SmartList>()).map(\.name))
        var order = existingLists.count
        for smart in export.smartLists where !existingLists.contains(smart.name) {
            guard let filter = smart.filter, let query = RTMConvert.query(fromFilter: filter),
                  (try? QueryParser(calendar: calendar, now: .now).parse(query)) != nil else {
                report.smartListsLeftOut.append(smart.name)
                continue
            }
            context.insert(SmartList(name: smart.name, query: query, sortOrder: order))
            order += 1
            report.smartListsAdded += 1
        }

        try context.save()
        return report
    }
}
