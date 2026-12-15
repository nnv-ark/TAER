import Foundation
import Testing

@testable import TaerKit

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func date(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    _ hour: Int,
    _ minute: Int = 0
) -> Date {
    utc.date(
        from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
    )!
}

@Test func mostRecentOccurrenceEarlierToday() {
    let schedule = DailySchedule(hour: 3)
    let now = date(2026, 12, 15, 10)
    #expect(schedule.mostRecentOccurrence(onOrBefore: now, calendar: utc) == date(2026, 12, 15, 3))
    #expect(schedule.nextOccurrence(after: now, calendar: utc) == date(2026, 12, 16, 3))
}

@Test func mostRecentOccurrenceBeforeTodaysHour() {
    let schedule = DailySchedule(hour: 3)
    let now = date(2026, 12, 15, 2, 59)
    #expect(schedule.mostRecentOccurrence(onOrBefore: now, calendar: utc) == date(2026, 12, 14, 3))
    #expect(schedule.nextOccurrence(after: now, calendar: utc) == date(2026, 12, 15, 3))
}

@Test func occurrenceAtExactlyTheScheduledInstant() {
    let schedule = DailySchedule(hour: 3)
    let now = date(2026, 12, 15, 3)
    #expect(schedule.mostRecentOccurrence(onOrBefore: now, calendar: utc) == now)
    #expect(schedule.nextOccurrence(after: now, calendar: utc) == date(2026, 12, 16, 3))
}

@Test func firstRunIsAlwaysDue() {
    let schedule = DailySchedule(hour: 3)
    #expect(
        schedule.isRunDue(lastRunAt: nil, now: date(2026, 12, 15, 10), calendar: utc)
    )
}

@Test func dueOnlyAfterTheMostRecentOccurrence() {
    let schedule = DailySchedule(hour: 3)

    #expect(
        schedule.isRunDue(
            lastRunAt: date(2026, 12, 15, 2),
            now: date(2026, 12, 15, 10),
            calendar: utc
        )
    )
    #expect(
        !schedule.isRunDue(
            lastRunAt: date(2026, 12, 15, 3),
            now: date(2026, 12, 15, 10),
            calendar: utc
        )
    )
    #expect(
        !schedule.isRunDue(
            lastRunAt: date(2026, 12, 15, 4),
            now: date(2026, 12, 16, 2, 59),
            calendar: utc
        )
    )
    #expect(
        schedule.isRunDue(
            lastRunAt: date(2026, 12, 15, 4),
            now: date(2026, 12, 16, 3, 1),
            calendar: utc
        )
    )
}

@Test func hourIsClamped() {
    #expect(DailySchedule(hour: -5).hour == 0)
    #expect(DailySchedule(hour: 24).hour == 23)
}
