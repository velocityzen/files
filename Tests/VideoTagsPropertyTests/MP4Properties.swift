// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MediaBytes
import MediaFuzzing
import Testing

@testable import VideoTags

@Suite("MP4 properties", .hegel)
struct MP4Properties {
    /// A text and how it reads, or none
    private static let text: Gen<String?> = .optional(
        .element(of: ["Título", "日本", " a ", "b", "", "  "]))

    private static func trimmed(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespaces)
        return trimmed?.isEmpty == true ? nil : trimmed
    }

    private static let date: Gen<(written: String, date: CaptureDate?)?> = .optional(
        .element(of: [
            (
                "2025-06-07T23:58:59+0900",
                CaptureDate(year: 2025, month: 6, day: 7, hour: 23, minute: 58, second: 59)
            ),
            (
                "2024-02-29T00:00:00Z",
                CaptureDate(year: 2024, month: 2, day: 29, hour: 0, minute: 0, second: 0)
            ),
            // Only a year is no date of a video
            ("2010", nil), ("", nil),
        ]))

    /// The list of QuickTime: names in one box, and items with their numbers in another
    private static func keyed(
        _ values: [(name: String, value: [UInt8])], in file: MovieFile
    ) -> [UInt8] {
        let names = values.flatMap { box("mdta", Array($0.name.utf8)) }
        return file.metadata(
            before: box("keys", [0, 0, 0, 0] + big(values.count, 4) + names),
            items: values.enumerated().map {
                MovieFile.item(big($0.offset + 1, 4), $0.element.value)
            })
    }

    /// An entry of the oldest list, with a second one after it as some programs write
    private static func userText(_ name: String, _ text: String, isMacRoman: Bool) -> [UInt8] {
        let roman = isMacRoman ? text.data(using: .macOSRoman).map(Array.init) : nil
        let bytes = roman ?? Array(text.utf8)
        // Its length has no zero at the start, which would end the first text too
        let second = [1, 0, 0, 0] + [UInt8](repeating: 120, count: 256)
        return box(name, big(bytes.count, 2) + [0, 0] + bytes + second)
    }

    /// The box with the date of a movie, in seconds, and other values after it
    private static func header(_ seconds: Int, isLong: Bool) -> [UInt8] {
        let version: [UInt8] = [isLong ? 1 : 0, 0, 0, 0]
        return version + big(seconds, isLong ? 8 : 4) + [UInt8](repeating: 9, count: 88)
    }

    /// Whatever lists a file has and however they are written, each tag comes from the best
    /// of them.
    @Test(.hegel(testCases: 2_000))
    func tagsReadBack() throws {
        try property(
            reaching: [
                "title of an item", "title of a key", "title of a user text", "date of a key",
                "date of a user text", "date of the header", "no date", "Mac Roman",
                "keys in the user data",
            ]
        ) { tc in
            var file = try tc.draw(MovieFile.any, named: "file")
            var expected = VideoTags()

            // The items of iTunes
            let title = try tc.draw(Self.text, named: "title")
            let show = try tc.draw(Self.text, named: "show")
            let number = Gen<Int?>.optional(.element(of: [0, 1, 12, 300]))
            let season = try tc.draw(number, named: "season")
            let episode = try tc.draw(number, named: "episode")
            let width = try tc.draw(.element(of: [2, 4]), named: "width")
            let numbers = [("tvsn", season), ("tves", episode)].compactMap { name, value in
                value.map { MovieFile.item(name, type: 21, big($0, width)) }
            }
            let texts = [("©nam", title), ("tvsh", show)].compactMap { name, value in
                value.map { MovieFile.item(name, Array($0.utf8)) }
            }
            (expected.show, expected.season, expected.episode) =
                (Self.trimmed(show), season, episode)

            // The keys of QuickTime, with others between them
            let keyTitle = try tc.draw(Self.text, named: "title of a key")
            let keyMake = try tc.draw(Self.text, named: "make of a key")
            let keyCamera = try tc.draw(Self.text, named: "camera of a key")
            let keyDate = try tc.draw(Self.date, named: "date of a key")
            let isAndroid = try tc.draw(.bool(), named: "is Android")
            let keys: [(String, String?)] = [
                ("com.apple.quicktime.software", "18.1"),
                (isAndroid ? "com.android.model" : "com.apple.quicktime.model", keyCamera),
                ("com.apple.quicktime.title", keyTitle),
                (isAndroid ? "com.android.manufacturer" : "com.apple.quicktime.make", keyMake),
                ("com.apple.quicktime.creationdate", keyDate?.written),
            ]
            let written = keys.compactMap { name, value in
                value.map { (name: name, value: Array($0.utf8)) }
            }
            let isReversed = try tc.draw(.bool(), named: "is reversed")

            // The oldest texts
            let isMacRoman = try tc.draw(.bool(), named: "is Mac Roman")
            let oldTitle = try tc.draw(Self.text, named: "old title")
            let oldMake = try tc.draw(Self.text, named: "old make")
            let oldCamera = try tc.draw(Self.text, named: "old camera")
            let oldDate = try tc.draw(Self.date, named: "old date")
            let userTexts = [
                ("©nam", oldTitle), ("©mak", oldMake), ("©mod", oldCamera),
                ("©day", oldDate?.written),
            ].compactMap { name, value in
                value.map { Self.userText(name, $0, isMacRoman: isMacRoman) }
            }
            .reduce(into: [UInt8]()) { $0 += $1 }

            // The header, in a short or a long form
            let created = try tc.draw(.element(of: [0, 1_000_000_000]), named: "created")
            let from1904 = try tc.draw(.bool(probability: 0.8), named: "from 1904")
            let seconds = created == 0 ? 0 : created + (from1904 ? 2_082_844_800 : 0)
            let isLong = try tc.draw(.bool(), named: "is long")
            file.header = Self.header(seconds, isLong: isLong)
            let headerDate =
                created == 0
                ? nil : CaptureDate(year: 2001, month: 9, day: 9, hour: 1, minute: 46, second: 40)

            expected.title =
                Self.trimmed(title) ?? Self.trimmed(keyTitle) ?? Self.trimmed(oldTitle)
            expected.make = Self.trimmed(keyMake) ?? Self.trimmed(oldMake)
            expected.camera = Self.trimmed(keyCamera) ?? Self.trimmed(oldCamera)
            expected.captured = keyDate?.date ?? oldDate?.date ?? headerDate

            // The list with keys has a box of its own, or the one where iTunes has its list
            let items = texts + numbers
            let keyed = Self.keyed(isReversed ? written.reversed() : written, in: file)
            let hasItems = try !items.isEmpty || tc.draw(.bool(), named: "has a list of items")
            let lists =
                hasItems
                ? keyed + file.userData(items: items, before: userTexts)
                : box("udta", userTexts + keyed)
            #expect(
                VideoTags.read(file.bytes(brand: "qt  ", lists)) == .success(expected))

            if expected.title != nil {
                try tc.event(
                    Self.trimmed(title) != nil
                        ? "title of an item"
                        : Self.trimmed(keyTitle) != nil ? "title of a key" : "title of a user text")
            }
            try tc.event(
                keyDate?.date != nil
                    ? "date of a key"
                    : oldDate?.date != nil
                        ? "date of a user text" : created == 0 ? "no date" : "date of the header")
            if !hasItems { try tc.event("keys in the user data") }
            if isMacRoman, oldTitle == "Título" { try tc.event("Mac Roman") }
        }
    }

    /// Data that a dashcam keeps where the lists belong does not hide the date.
    @Test(.hegel(testCases: 200))
    func dataThatIsNoList() throws {
        try property { tc in
            var file = MovieFile()
            file.header = Self.header(3_082_844_800, isLong: false)
            // A length that is more than the box has, as letters are
            let start: UInt8 = try tc.draw(.integer(in: 65...122), named: "start")
            let rest = try tc.draw(.bytes(count: 0...50), named: "rest")
            let data = [start] + rest
            #expect(
                VideoTags.read(file.bytes(brand: "mp42", box("udta", data)))
                    == .success(
                        VideoTags(
                            captured: CaptureDate(
                                year: 2001, month: 9, day: 9, hour: 1, minute: 46, second: 40))))
        }
    }
}

#endif
