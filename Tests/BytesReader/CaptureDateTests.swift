import Testing

@testable import BytesReader

@Suite("Capture date")
struct CaptureDateTests {
    private func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0,
        _ second: Int = 0
    ) -> CaptureDate? {
        CaptureDate(
            year: year, month: month, day: day, hour: hour, minute: minute, second: second)
    }

    @Test("Each month has its last day and no day after it")
    func monthLengths() {
        let lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        for (index, length) in lengths.enumerated() {
            #expect(date(2023, index + 1, length) != nil)
            #expect(date(2023, index + 1, length + 1) == nil)
        }
    }

    @Test(
        "February has 29 days in leap years only",
        arguments: [(2024, true), (2023, false), (2000, true), (1900, false)])
    func leapYears(year: Int, isLeap: Bool) {
        #expect((date(year, 2, 29) != nil) == isLeap)
    }

    @Test("What a clock can't show is no date, the zeros of a clock that was never set included")
    func impossible() {
        #expect(date(0, 0, 0) == nil)
        #expect(date(2024, 0, 1) == nil)
        #expect(date(2024, 13, 1) == nil)
        #expect(date(2024, 1, 0) == nil)
        #expect(date(2024, 1, 1, 24) == nil)
        #expect(date(2024, 1, 1, 0, 60) == nil)
        #expect(date(2024, 1, 1, 0, 0, 61) == nil)
        #expect(date(2024, 1, 1, -1) == nil)
        #expect(date(2016, 12, 31, 23, 59, 60) != nil)
    }

    @Test(
        "A date in text has any separators, and what follows the seconds is left out",
        arguments: [
            "2026:12:26 01:02:03", "2026/12/26 1:2:3", "2026-12-26T01:02:03+05:00",
            "2026:12:26 01:02:03.75",
        ])
    func text(text: String) {
        #expect(CaptureDate(text) == date(2026, 12, 26, 1, 2, 3))
    }

    @Test(
        "Text with no full date is no date",
        arguments: [
            "", "    :  :     :  :  ", "0000:00:00 00:00:00", "2026:12:26", "26:12:26 01:02:03",
            "20261226010203", "2026:02:30 01:02:03", "99999999999999999999:1:1 1:1:1",
        ])
    func noText(text: String) {
        #expect(CaptureDate(text) == nil)
    }
}
