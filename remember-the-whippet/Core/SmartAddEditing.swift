import Foundation

/// One chip under the Smart Add field: what the parser understood, and the typed
/// text to take out of the line when the chip is tapped.
nonisolated struct SmartAddChip: Equatable, Identifiable, Sendable {
    enum Kind: Equatable, Hashable, Sendable {
        case due, priority, repeatRule
        case tag(String)
    }

    var kind: Kind
    /// For a tag this is the plain name; the screen adds the tag's emoji and colour.
    var text: String
    /// Every token in the line that feeds this chip. Removing all of them removes the chip.
    var sources: [String]

    var id: Kind { kind }
}

nonisolated enum SmartAddEditing {
    /// The chips for a parsed line, in the order due, priority, tags, repeat.
    static func chips(for result: SmartAddResult, calendar: Calendar, now: Date) -> [SmartAddChip] {
        var chips: [SmartAddChip] = []
        func sources(_ kind: SmartAddResult.Token.Kind) -> [String] {
            result.tokens.filter { $0.kind == kind }.map(\.source)
        }
        if let due = result.due {
            chips.append(SmartAddChip(kind: .due, text: "Due " + dueText(due, calendar: calendar, now: now), sources: sources(.due)))
        }
        if result.priority > 0 {
            chips.append(SmartAddChip(kind: .priority, text: "Priority \(result.priority)", sources: sources(.priority)))
        }
        for name in result.tags {
            let tagSources = sources(.tag).filter { $0.dropFirst().lowercased() == name }
            chips.append(SmartAddChip(kind: .tag(name), text: name, sources: tagSources))
        }
        if let rule = result.repeatRule {
            chips.append(SmartAddChip(kind: .repeatRule, text: rule.summary, sources: sources(.repeatRule)))
        }
        return chips
    }

    /// "Fri 18 Dec", "Fri 18 Dec 09:30", or with the year when it isn't this year.
    static func dueText(_ due: DueDate, calendar: Calendar, now: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        let sameYear = calendar.component(.year, from: due.date) == calendar.component(.year, from: now)
        formatter.dateFormat = sameYear ? "EEE d MMM" : "EEE d MMM yyyy"
        var text = formatter.string(from: due.date)
        if due.hasTime {
            formatter.dateFormat = "HH:mm"
            text += " " + formatter.string(from: due.date)
        }
        return text
    }

    /// Takes a chip's tokens out of the line, as whole words, and tidies the spaces.
    /// A trailing space is kept so typing can carry on.
    static func removing(_ chip: SmartAddChip, from line: String) -> String {
        var words = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        for source in chip.sources {
            let target = source.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard !target.isEmpty, target.count <= words.count else { continue }
            for start in stride(from: words.count - target.count, through: 0, by: -1)
            where Array(words[start..<start + target.count]) == target {
                words.removeSubrange(start..<start + target.count)
                break
            }
        }
        let joined = words.joined(separator: " ")
        return joined.isEmpty || !(line.last?.isWhitespace ?? false) ? joined : joined + " "
    }
}

/// Rules for tag names: what Smart Add can type after `#`.
nonisolated enum TagName {
    /// Lower case, no leading `#`, no spaces; nil if it can't be a tag.
    static func normalised(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while name.hasPrefix("#") { name.removeFirst() }
        guard !name.isEmpty,
              !name.contains(where: { $0.isWhitespace || $0 == "#" }),
              !name.allSatisfy(\.isNumber) else { return nil }
        return name
    }
}

/// Keeps a tag's emoji to a single emoji.
nonisolated enum EmojiInput {
    /// The last emoji in what was typed, so typing a new one replaces the old. Nil if there is none.
    static func single(from text: String) -> String? {
        text.last(where: isEmoji).map(String.init)
    }

    static func isEmoji(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation
            || (first.properties.isEmoji && character.unicodeScalars.count > 1)
    }
}

/// The quick-pick buttons under Smart Add (Due, Priority, Tag, Repeat). Each writes ordinary
/// Smart Add text into the line, so typing and tapping always agree.
nonisolated enum QuickPick {
    /// Replaces the line's due date, priority or repeat with `token` (nil just removes it).
    /// For a tag, `token` is added if the line doesn't have it yet.
    static func set(_ kind: SmartAddChip.Kind, to token: String?, in line: String, calendar: Calendar, now: Date) -> String {
        let parsed = SmartAddParser(calendar: calendar, now: now).parse(line)
        let chips = SmartAddEditing.chips(for: parsed, calendar: calendar, now: now)
        var result = line
        if case .tag = kind {
            if chips.contains(where: { $0.kind == kind }) { return line }
        } else {
            for chip in chips where chip.kind == kind {
                result = SmartAddEditing.removing(chip, from: result)
            }
        }
        result = result.trimmingCharacters(in: .whitespaces)
        if let token { result = result.isEmpty ? token : result + " " + token }
        return result + " "
    }

    /// The due dates offered: today, tomorrow, the next five weekdays by name, and in a week.
    static func dueChoices(calendar: Calendar, now: Date) -> [(title: String, token: String)] {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        var choices = [("Today", "^today"), ("Tomorrow", "^tomorrow")]
        let today = calendar.startOfDay(for: now)
        for offset in 2...6 {
            let day = calendar.adding(days: offset, to: today)
            formatter.dateFormat = "EEEE"
            let name = formatter.string(from: day)
            formatter.dateFormat = "EEE"
            choices.append((name, "^" + formatter.string(from: day).lowercased()))
        }
        choices.append(("In a week", "^in 1 week"))
        return choices
    }

    static let repeatChoices: [(title: String, token: String)] = [
        ("Every day", "*every day"), ("Every week", "*every week"), ("Every month", "*every month"),
        ("Every year", "*every year"), ("After 1 day", "*after 1 day"), ("After 1 week", "*after 1 week"),
        ("After 1 month", "*after 1 month"),
    ]
}
