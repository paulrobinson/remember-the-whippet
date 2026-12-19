import Foundation
import Testing
@testable import remember_the_whippet

struct DueDateParserTests {
    let parser = DueDateParser(calendar: Fixtures.calendar, now: Fixtures.now)

    @Test func relativeWords() {
        #expect(parser.parse("today") == Fixtures.day(2026, 12, 19))
        #expect(parser.parse("tod") == Fixtures.day(2026, 12, 19))
        #expect(parser.parse("tomorrow") == Fixtures.day(2026, 12, 20))
        #expect(parser.parse("tom") == Fixtures.day(2026, 12, 20))
        #expect(parser.parse("yesterday") == Fixtures.day(2026, 12, 18))
    }

    @Test func weekdayMeansTheNextOneCountingToday() {
        // Today is Saturday 19 December.
        #expect(parser.parse("sat") == Fixtures.day(2026, 12, 19))
        #expect(parser.parse("fri") == Fixtures.day(2026, 12, 25))
        #expect(parser.parse("Monday") == Fixtures.day(2026, 12, 21))
        #expect(parser.parse("sun") == Fixtures.day(2026, 12, 20))
    }

    @Test func inSomeDaysWeeksOrMonths() {
        #expect(parser.parse("in 3 days") == Fixtures.day(2026, 12, 22))
        #expect(parser.parse("in 2 weeks") == Fixtures.day(2027, 1, 2))
        #expect(parser.parse("in a month") == Fixtures.day(2027, 1, 19))
        #expect(parser.parse("in a fortnight") == Fixtures.day(2027, 1, 2))
        #expect(parser.parse("in 1 year") == Fixtures.day(2027, 12, 19))
    }

    @Test func ukDatesWithoutAYearMoveToNextYearWhenPast() {
        #expect(parser.parse("25 dec") == Fixtures.day(2026, 12, 25))
        #expect(parser.parse("3 jan") == Fixtures.day(2027, 1, 3))
        #expect(parser.parse("3rd january") == Fixtures.day(2027, 1, 3))
        #expect(parser.parse("jan 3") == Fixtures.day(2027, 1, 3))
        #expect(parser.parse("3/1") == Fixtures.day(2027, 1, 3))
        #expect(parser.parse("19 dec") == Fixtures.day(2026, 12, 19))
    }

    @Test func datesWithAYear() {
        #expect(parser.parse("3 jan 2028") == Fixtures.day(2028, 1, 3))
        #expect(parser.parse("3/1/28") == Fixtures.day(2028, 1, 3))
        #expect(parser.parse("3/1/2028") == Fixtures.day(2028, 1, 3))
        #expect(parser.parse("2028-01-03") == Fixtures.day(2028, 1, 3))
    }

    @Test func times() {
        #expect(parser.parse("mon 9am") == Fixtures.at(2026, 12, 21, 9))
        #expect(parser.parse("mon at 9:30am") == Fixtures.at(2026, 12, 21, 9, 30))
        #expect(parser.parse("tomorrow 2 pm") == Fixtures.at(2026, 12, 20, 14))
        #expect(parser.parse("3 jan 14:00") == Fixtures.at(2027, 1, 3, 14))
        #expect(parser.parse("9pm") == Fixtures.at(2026, 12, 19, 21))
        #expect(parser.parse("12am") == Fixtures.at(2026, 12, 19, 0))
        #expect(parser.parse("noon") == Fixtures.at(2026, 12, 19, 12))
    }

    @Test func rejectsWhatItCannotRead() {
        #expect(parser.parse("") == nil)
        #expect(parser.parse("someday") == nil)
        #expect(parser.parse("31 feb") == nil)
        #expect(parser.parse("13/13") == nil)
        #expect(parser.parse("9") == nil)
        #expect(parser.parse("25:00") == nil)
        #expect(parser.parse("in 2 lifetimes") == nil)
    }
}
