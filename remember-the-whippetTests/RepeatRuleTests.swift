import Foundation
import Testing
@testable import remember_the_whippet

struct RepeatRuleParserTests {
    @Test func simpleWords() {
        #expect(RepeatRuleParser.parse("daily") == RepeatRule(kind: .every, frequency: .daily))
        #expect(RepeatRuleParser.parse("weekly") == RepeatRule(kind: .every, frequency: .weekly))
        #expect(RepeatRuleParser.parse("fortnightly") == RepeatRule(kind: .every, frequency: .weekly, interval: 2))
        #expect(RepeatRuleParser.parse("monthly") == RepeatRule(kind: .every, frequency: .monthly))
        #expect(RepeatRuleParser.parse("yearly") == RepeatRule(kind: .every, frequency: .yearly))
    }

    @Test func everyWithCounts() {
        #expect(RepeatRuleParser.parse("every day") == RepeatRule(kind: .every, frequency: .daily))
        #expect(RepeatRuleParser.parse("every 3 days") == RepeatRule(kind: .every, frequency: .daily, interval: 3))
        #expect(RepeatRuleParser.parse("every 2 weeks") == RepeatRule(kind: .every, frequency: .weekly, interval: 2))
        #expect(RepeatRuleParser.parse("every other week") == RepeatRule(kind: .every, frequency: .weekly, interval: 2))
        #expect(RepeatRuleParser.parse("every month") == RepeatRule(kind: .every, frequency: .monthly))
    }

    @Test func weekdays() {
        #expect(RepeatRuleParser.parse("every mon, thu")?.weekdays == [.monday, .thursday])
        #expect(RepeatRuleParser.parse("every thu and mon")?.weekdays == [.monday, .thursday])
        #expect(RepeatRuleParser.parse("every weekday")?.weekdays == Weekday.workdays)
        let fortnightly = RepeatRuleParser.parse("every 2 weeks on mon")
        #expect(fortnightly == RepeatRule(kind: .every, frequency: .weekly, interval: 2, weekdays: [.monday]))
    }

    @Test func monthlyPatterns() {
        #expect(RepeatRuleParser.parse("every month on the 1st") == RepeatRule(kind: .every, frequency: .monthly, monthDay: 1))
        #expect(RepeatRuleParser.parse("every last fri") == RepeatRule(kind: .every, frequency: .monthly, weekdays: [.friday], setPosition: -1))
        #expect(RepeatRuleParser.parse("every 2nd tue") == RepeatRule(kind: .every, frequency: .monthly, weekdays: [.tuesday], setPosition: 2))
        #expect(RepeatRuleParser.parse("every month on the last fri") == RepeatRule(kind: .every, frequency: .monthly, weekdays: [.friday], setPosition: -1))
    }

    @Test func afterRules() {
        #expect(RepeatRuleParser.parse("after 3 days") == RepeatRule(kind: .after, frequency: .daily, interval: 3))
        #expect(RepeatRuleParser.parse("after a week") == RepeatRule(kind: .after, frequency: .weekly))
        #expect(RepeatRuleParser.parse("after 2 months") == RepeatRule(kind: .after, frequency: .monthly, interval: 2))
    }

    @Test func rejectsNonsense() {
        #expect(RepeatRuleParser.parse("") == nil)
        #expect(RepeatRuleParser.parse("whenever") == nil)
        #expect(RepeatRuleParser.parse("every banana") == nil)
        #expect(RepeatRuleParser.parse("every 0 days") == nil)
        #expect(RepeatRuleParser.parse("every day on mon") == nil)
    }

    @Test func summaries() {
        #expect(RepeatRuleParser.parse("every month")?.summary == "Every month")
        #expect(RepeatRuleParser.parse("every 2 weeks")?.summary == "Every 2 weeks")
        #expect(RepeatRuleParser.parse("every mon, thu")?.summary == "Every Mon, Thu")
        #expect(RepeatRuleParser.parse("every weekday")?.summary == "Every weekday")
        #expect(RepeatRuleParser.parse("every month on the 1st")?.summary == "Every month on the 1st")
        #expect(RepeatRuleParser.parse("every last fri")?.summary == "Every last Fri")
        #expect(RepeatRuleParser.parse("after 3 days")?.summary == "After 3 days")
        #expect(RepeatRuleParser.parse("after a week")?.summary == "After a week")
    }
}

struct RepeatSchedulerTests {
    let scheduler = RepeatScheduler(calendar: Fixtures.calendar)
    let completedToday = Fixtures.now

    @Test func everyCatchesUpOneDateAtATime() {
        // Weekly, due Mon 7 Dec, completed Tue 15 Dec: next is Mon 14 Dec, still overdue.
        let next = scheduler.nextDue(
            current: Fixtures.day(2026, 12, 7),
            completedAt: Fixtures.date(2026, 12, 15, 9),
            rule: RepeatRule(kind: .every, frequency: .weekly))
        #expect(next == Fixtures.day(2026, 12, 14))
    }

    @Test func afterCountsFromCompletion() {
        let next = scheduler.nextDue(
            current: Fixtures.day(2026, 12, 1),
            completedAt: completedToday,
            rule: RepeatRule(kind: .after, frequency: .daily, interval: 3))
        #expect(next == Fixtures.day(2026, 12, 22))
    }

    @Test func dueTimeCarriesOver() {
        let next = scheduler.nextDue(
            current: Fixtures.at(2026, 12, 19, 9),
            completedAt: completedToday,
            rule: RepeatRule(kind: .every, frequency: .daily))
        #expect(next == Fixtures.at(2026, 12, 20, 9))
    }

    @Test func noDueDateCountsFromCompletion() {
        let next = scheduler.nextDue(
            current: nil, completedAt: completedToday,
            rule: RepeatRule(kind: .every, frequency: .weekly))
        #expect(next == Fixtures.day(2026, 12, 26))
    }

    @Test func weekdayList() {
        let rule = RepeatRule(kind: .every, frequency: .weekly, weekdays: [.monday, .thursday])
        #expect(scheduler.nextDue(current: Fixtures.day(2026, 12, 21), completedAt: completedToday, rule: rule) == Fixtures.day(2026, 12, 24))
        #expect(scheduler.nextDue(current: Fixtures.day(2026, 12, 24), completedAt: completedToday, rule: rule) == Fixtures.day(2026, 12, 28))
    }

    @Test func everyOtherMonday() {
        let rule = RepeatRule(kind: .every, frequency: .weekly, interval: 2, weekdays: [.monday])
        #expect(scheduler.nextDue(current: Fixtures.day(2026, 12, 7), completedAt: completedToday, rule: rule) == Fixtures.day(2026, 12, 21))
    }

    @Test func monthOnTheFirst() {
        let rule = RepeatRule(kind: .every, frequency: .monthly, monthDay: 1)
        #expect(scheduler.nextDue(current: Fixtures.day(2026, 12, 1), completedAt: completedToday, rule: rule) == Fixtures.day(2027, 1, 1))
    }

    @Test func monthOnThe31stClampsToShortMonths() {
        let rule = RepeatRule(kind: .every, frequency: .monthly, monthDay: 31)
        #expect(scheduler.nextDue(current: Fixtures.day(2027, 1, 31), completedAt: completedToday, rule: rule) == Fixtures.day(2027, 2, 28))
        #expect(scheduler.nextDue(current: Fixtures.day(2027, 2, 28), completedAt: completedToday, rule: rule) == Fixtures.day(2027, 3, 31))
    }

    @Test func lastFridayOfTheMonth() {
        let rule = RepeatRule(kind: .every, frequency: .monthly, weekdays: [.friday], setPosition: -1)
        #expect(scheduler.nextDue(current: Fixtures.day(2026, 12, 25), completedAt: completedToday, rule: rule) == Fixtures.day(2027, 1, 29))
    }

    @Test func secondTuesday() {
        let rule = RepeatRule(kind: .every, frequency: .monthly, weekdays: [.tuesday], setPosition: 2)
        #expect(scheduler.nextDue(current: Fixtures.day(2026, 12, 8), completedAt: completedToday, rule: rule) == Fixtures.day(2027, 1, 12))
    }

    @Test func yearly() {
        let rule = RepeatRule(kind: .every, frequency: .yearly)
        #expect(scheduler.nextDue(current: Fixtures.day(2026, 3, 5), completedAt: completedToday, rule: rule) == Fixtures.day(2027, 3, 5))
    }

    @Test func postpone() {
        #expect(scheduler.postponed(Fixtures.day(2026, 12, 19), now: Fixtures.now) == Fixtures.day(2026, 12, 20))
        #expect(scheduler.postponed(Fixtures.at(2026, 12, 19, 9), now: Fixtures.now) == Fixtures.at(2026, 12, 20, 9))
        #expect(scheduler.postponed(nil, now: Fixtures.now) == Fixtures.day(2026, 12, 20))
        // An overdue task goes to tomorrow, keeping its time.
        #expect(scheduler.postponed(Fixtures.day(2026, 12, 15), now: Fixtures.now) == Fixtures.day(2026, 12, 20))
        #expect(scheduler.postponed(Fixtures.at(2026, 12, 10, 18), now: Fixtures.now) == Fixtures.at(2026, 12, 20, 18))
        // A future task moves on one day as before.
        #expect(scheduler.postponed(Fixtures.day(2026, 12, 25), now: Fixtures.now) == Fixtures.day(2026, 12, 26))
    }
}
