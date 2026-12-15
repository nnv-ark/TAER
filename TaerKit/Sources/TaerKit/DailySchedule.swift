import Foundation

/// Daily schedule arithmetic. Pure, so it can be tested with a fixed calendar and time zone.
public struct DailySchedule: Sendable, Equatable {
    public let hour: Int

    public init(hour: Int) {
        self.hour = min(max(hour, 0), 23)
    }

    /// The most recent occurrence of the daily hour at or before `now`.
    public func mostRecentOccurrence(
        onOrBefore now: Date,
        calendar: Calendar = .current
    ) -> Date {
        let today = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
        if today <= now { return today }
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    /// The next occurrence of the daily hour strictly after `now`.
    public func nextOccurrence(
        after now: Date,
        calendar: Calendar = .current
    ) -> Date {
        let today = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
        if today > now { return today }
        return calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }

    /// A run is due when there has never been a run, or the last run predates the most recent
    /// scheduled occurrence.
    public func isRunDue(
        lastRunAt: Date?,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard let lastRunAt else { return true }
        return lastRunAt < mostRecentOccurrence(onOrBefore: now, calendar: calendar)
    }
}
