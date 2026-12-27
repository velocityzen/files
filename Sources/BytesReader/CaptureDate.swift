/// The date and time at which a photo or a video was taken, as the clock of the camera showed it.
///
/// A capture date has no time zone, because most cameras do not record one. It is therefore the
/// same on every computer. A capture date is always a real date in the Gregorian calendar.
public struct CaptureDate: Sendable, Equatable, Hashable {
    /// The year, from 1 to 9999.
    public let year: Int
    /// The month, from 1 to 12.
    public let month: Int
    /// The day of the month, from 1 to 31.
    public let day: Int
    /// The hour, from 0 to 23.
    public let hour: Int
    /// The minute, from 0 to 59.
    public let minute: Int
    /// The second, from 0 to 60. The value 60 is a leap second.
    public let second: Int

    /// Creates a capture date from its parts.
    ///
    /// The result is `nil` if the calendar or the clock has no such date, such as 30 February. It
    /// is also `nil` if all parts are zero, which is what a camera writes if its clock is not set.
    ///
    /// ```swift
    /// CaptureDate(year: 2026, month: 12, day: 26, hour: 13, minute: 14, second: 15)
    /// CaptureDate(year: 2026, month: 2, day: 30, hour: 0, minute: 0, second: 0)  // nil
    /// ```
    ///
    /// - Parameters:
    ///   - year: The year, from 1 to 9999.
    ///   - month: The month, from 1 to 12.
    ///   - day: The day of the month.
    ///   - hour: The hour, from 0 to 23.
    ///   - minute: The minute, from 0 to 59.
    ///   - second: The second, from 0 to 60.
    public init?(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
        guard (1...9999).contains(year), (1...12).contains(month),
            (1...Self.days(in: month, of: year)).contains(day), (0...23).contains(hour),
            (0...59).contains(minute),
            // 60 is a leap second
            (0...60).contains(second)
        else {
            return nil
        }
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    /// Creates a capture date from the text that cameras write, such as `2026:12:26 01:02:03`.
    ///
    /// The text can use any separators. Text after the seconds, such as a time zone, is ignored.
    ///
    /// - Parameter text: The year, month, day, hour, minute and second, in this order.
    package init?(_ text: String) {
        let numbers = text.split(maxSplits: 6) { !("0"..."9").contains($0) }.prefix(6)
        let values = numbers.compactMap { Int($0) }
        guard values.count == 6, numbers.first?.count == 4 else {
            return nil
        }
        self.init(
            year: values[0], month: values[1], day: values[2], hour: values[3],
            minute: values[4], second: values[5])
    }

    /// Creates a capture date from the number of seconds since the start of 1970, in UTC.
    ///
    /// The result is `nil` for zero and for negative numbers. They mean that the camera wrote no
    /// time, because no digital camera existed then.
    package init?(secondsSince1970 seconds: Int) {
        guard seconds > 0 else {
            return nil
        }
        let secondsPerDay = 86_400
        let time = seconds % secondsPerDay
        guard let day = Self.day(seconds / secondsPerDay) else {
            return nil
        }
        self.init(
            year: day.year, month: day.month, day: day.day, hour: time / 3600,
            minute: time / 60 % 60, second: time % 60)
    }

    /// Converts a number of days since the start of 1970 to a date, or to `nil` after year 9999.
    ///
    /// The calendar repeats every 400 years, which is one era here. Years start in March in this
    /// calculation, so that the leap day is the last day of a year.
    private static func day(_ days: Int) -> (year: Int, month: Int, day: Int)? {
        guard days < 2_932_897 else {
            return nil
        }
        // Count from 1 March of the year 0
        let days = days + 719_468
        let era = days / 146_097
        let dayOfEra = days % 146_097
        let yearOfEra =
            (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthFromMarch = (5 * dayOfYear + 2) / 153
        let month = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9
        return (
            year: yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month: month,
            day: dayOfYear - (153 * monthFromMarch + 2) / 5 + 1
        )
    }

    /// Returns the number of days in a month.
    private static func days(in month: Int, of year: Int) -> Int {
        switch month {
            case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
            case 4, 6, 9, 11: 30
            default: 31
        }
    }
}
