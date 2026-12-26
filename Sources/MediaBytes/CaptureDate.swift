/// When a photo or a video was taken, as the camera's clock showed it. It has no time zone, so
/// it reads the same on every computer.
public struct CaptureDate: Sendable, Equatable, Hashable {
    public let year: Int
    public let month: Int
    public let day: Int
    public let hour: Int
    public let minute: Int
    public let second: Int

    /// A date that a calendar and a clock can show, or nil. A camera whose clock was never set
    /// writes zeros, which are no date.
    public init?(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
        guard (1...9999).contains(year), (1...12).contains(month),
            (1...Self.days(in: month, of: year)).contains(day), (0...23).contains(hour),
            (0...59).contains(minute),
            // A leap second is a real one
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

    /// The date in text such as `2026:12:26 01:02:03`, as cameras write it, with any separators.
    /// What follows the seconds, such as a time zone, is left out.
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

    private static func days(in month: Int, of year: Int) -> Int {
        switch month {
            case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
            case 4, 6, 9, 11: 30
            default: 31
        }
    }
}
