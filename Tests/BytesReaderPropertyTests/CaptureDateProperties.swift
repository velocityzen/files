// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import Foundation
import HegelTesting
import Testing

@Suite("Capture date properties", .hegel)
struct CaptureDateProperties {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// A count of seconds is the date that Foundation's calendar has for it, up to the year
    /// 9999. Times before and after what a camera can write are no dates.
    @Test(
        .hegel(testCases: 2_000),
        arguments: [0...4_102_444_800, 0...253_402_300_799, -10...10, 253_402_300_790...Int.max])
    func secondsMatchFoundation(range: ClosedRange<Int>) throws {
        try property { tc in
            let seconds = try tc.draw(.int(in: range), named: "seconds")
            let parts = Self.utc.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: Date(timeIntervalSince1970: TimeInterval(seconds)))
            let expected =
                seconds <= 0 || seconds > 253_402_300_799
                ? nil
                : CaptureDate(
                    year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0,
                    hour: parts.hour ?? 0, minute: parts.minute ?? 0, second: parts.second ?? 0)
            #expect(CaptureDate(secondsSince1970: seconds) == expected)
        }
    }
}

#endif
