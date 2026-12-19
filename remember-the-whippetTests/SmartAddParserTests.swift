import Foundation
import Testing
@testable import remember_the_whippet

struct SmartAddParserTests {
    let parser = SmartAddParser(calendar: Fixtures.calendar, now: Fixtures.now)

    @Test func specExample() {
        let result = parser.parse("Pay window cleaner ^fri !2 #home #money *every month")
        #expect(result.name == "Pay window cleaner")
        #expect(result.due == Fixtures.day(2026, 12, 25))
        #expect(result.priority == 2)
        #expect(result.tags == ["home", "money"])
        #expect(result.repeatRule == RepeatRule(kind: .every, frequency: .monthly))
        #expect(result.tokens.map(\.source) == ["^fri", "!2", "#home", "#money", "*every month"])
    }

    @Test func quickTask() {
        let result = parser.parse("Buy coffee ^today !2")
        #expect(result.name == "Buy coffee")
        #expect(result.due == Fixtures.day(2026, 12, 19))
        #expect(result.priority == 2)
        #expect(result.tags.isEmpty)
        #expect(result.repeatRule == nil)
    }

    @Test func multiWordDateTakesTheLongestReadablePhrase() {
        let result = parser.parse("Dentist ^3 jan 9:30am #health")
        #expect(result.name == "Dentist")
        #expect(result.due == Fixtures.at(2027, 1, 3, 9, 30))
        #expect(result.tags == ["health"])
    }

    @Test func dateCanStopBeforeOrdinaryWords() {
        let result = parser.parse("Call ^tomorrow about the boiler")
        #expect(result.name == "Call about the boiler")
        #expect(result.due == Fixtures.day(2026, 12, 20))
    }

    @Test func unreadableTokensStayInTheName() {
        let result = parser.parse("Call Bob ^someday !9 # *whenever")
        #expect(result.name == "Call Bob ^someday !9 # *whenever")
        #expect(result.due == nil)
        #expect(result.priority == 0)
        #expect(result.tokens.isEmpty)
    }

    @Test func numberOnlyHashIsNotATag() {
        let result = parser.parse("Read Book #2 #reading")
        #expect(result.name == "Read Book #2")
        #expect(result.tags == ["reading"])
    }

    @Test func tagsAreLowercasedAndNotRepeated() {
        let result = parser.parse("Groceries #Shopping #shopping")
        #expect(result.tags == ["shopping"])
    }

    @Test func afterRepeats() {
        let result = parser.parse("Water plants *after 3 days !3")
        #expect(result.name == "Water plants")
        #expect(result.repeatRule == RepeatRule(kind: .after, frequency: .daily, interval: 3))
        #expect(result.priority == 3)
    }

    @Test func weekdayListRepeat() {
        let result = parser.parse("Gym ^mon *every mon, thu")
        #expect(result.name == "Gym")
        #expect(result.repeatRule?.weekdays == [.monday, .thursday])
    }

    @Test func newTagsAreReported() {
        let result = parser.parse("Thing #home #garden")
        #expect(result.newTags(existing: ["home", "money"]) == ["garden"])
    }
}
