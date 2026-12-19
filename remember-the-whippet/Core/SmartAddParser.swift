import Foundation

/// The result of reading one Smart Add line.
nonisolated struct SmartAddResult: Equatable, Sendable {
    /// One recognised piece of the line, shown as a chip under the field.
    struct Token: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case due, priority, tag, repeatRule }
        var kind: Kind
        /// Exactly what was typed for this token, e.g. "^mon 9am". Removing this text
        /// from the line and parsing again removes the chip.
        var source: String
    }

    var name: String
    var due: DueDate?
    /// 1, 2 or 3; 0 means no priority.
    var priority: Int = 0
    /// Lowercased tag names in the order typed, without duplicates.
    var tags: [String] = []
    var repeatRule: RepeatRule?
    var tokens: [Token] = []

    /// Tags in this line that don't exist yet, so the app can ask before creating them.
    func newTags(existing: Set<String>) -> [String] {
        tags.filter { !existing.contains($0) }
    }
}

/// Reads a Smart Add line such as `Pay window cleaner ^fri !2 #home *every month`.
///
/// - `^` due date, see `DueDateParser` (may span several words: `^3 jan 9am`)
/// - `!1`, `!2`, `!3` priority
/// - `#name` tag
/// - `*` repeat rule, see `RepeatRuleParser` (may span several words)
///
/// Anything not recognised stays in the task name, so nothing typed is lost.
/// If a token type appears twice, the last one wins.
nonisolated struct SmartAddParser {
    var calendar: Calendar
    var now: Date

    init(calendar: Calendar, now: Date) {
        self.calendar = calendar
        self.now = now
    }

    func parse(_ line: String) -> SmartAddResult {
        let words = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let dateParser = DueDateParser(calendar: calendar, now: now)
        var result = SmartAddResult(name: "")
        var nameWords: [String] = []

        var index = 0
        while index < words.count {
            let word = words[index]

            if word.hasPrefix("^") || word.hasPrefix("*") {
                let isDue = word.hasPrefix("^")
                if let match = longestMatch(words, from: index, parse: { text in
                    isDue ? (dateParser.parse(text) != nil) : (RepeatRuleParser.parse(text) != nil)
                }) {
                    let consumed = match.0
                    let source = match.1
                    let text = Self.stripMarker(source)
                    if isDue {
                        result.due = dateParser.parse(text)
                        result.tokens.append(.init(kind: .due, source: source))
                    } else {
                        result.repeatRule = RepeatRuleParser.parse(text)
                        result.tokens.append(.init(kind: .repeatRule, source: source))
                    }
                    index += consumed
                    continue
                }
            } else if word.hasPrefix("!"), let priority = Int(word.dropFirst()), (1...3).contains(priority), word.count == 2 {
                result.priority = priority
                result.tokens.append(.init(kind: .priority, source: word))
                index += 1
                continue
            } else if word.hasPrefix("#"), let tag = Self.tagName(word) {
                if !result.tags.contains(tag) { result.tags.append(tag) }
                result.tokens.append(.init(kind: .tag, source: word))
                index += 1
                continue
            }

            nameWords.append(word)
            index += 1
        }

        result.name = nameWords.joined(separator: " ")
        return result
    }

    /// Tries the longest run of words starting at `start` (stopping before the next
    /// marked word) that parses, so `^3 jan 9am` beats `^3 jan`.
    private func longestMatch(_ words: [String], from start: Int, parse: (String) -> Bool) -> (Int, String)? {
        var end = start + 1
        while end < words.count, !Self.isMarked(words[end]) { end += 1 }
        for length in stride(from: end - start, through: 1, by: -1) {
            let source = words[start..<(start + length)].joined(separator: " ")
            let text = Self.stripMarker(source)
            if !text.trimmingCharacters(in: .whitespaces).isEmpty, parse(text) {
                return (length, source)
            }
        }
        return nil
    }

    private static func isMarked(_ word: String) -> Bool {
        guard let first = word.first else { return false }
        return "^!#*".contains(first)
    }

    private static func stripMarker(_ source: String) -> String {
        String(source.dropFirst())
    }

    /// A tag is letters, digits, `-` or `_`, with at least one letter. "#1" is not a tag.
    static func tagName(_ word: String) -> String? {
        let name = word.dropFirst().lowercased()
        guard !name.isEmpty,
              name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
              name.contains(where: \.isLetter) else { return nil }
        return name
    }
}
