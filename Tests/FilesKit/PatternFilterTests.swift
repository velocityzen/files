import Foundation
import HegelTesting
import MusicTags
import Testing

@testable import FilesKit

@Suite("Pattern filters")
struct PatternFilterTests {
    private static func path(
        _ pattern: String, track: Int? = nil, tracks: Int? = nil, disc: Int? = nil,
        discs: Int? = nil
    ) throws -> Result<String, MissingTags> {
        let tags = MusicTags(
            title: "T", album: "A", track: track, trackTotal: tracks, disc: disc, discTotal: discs)
        return try PathPattern.parse(pattern, for: .music).get()
            .path(for: MediaFile(name: "a.mp3", modified: nil, tags: .music(tags)))
    }

    @Test("A disc has a number only if the album has several")
    func discs() throws {
        let pattern = "{disc:gt(1)-}{title}"
        #expect(try Self.path(pattern, disc: 1, discs: 1) == .success("T.mp3"))
        #expect(try Self.path(pattern, disc: 1) == .success("T.mp3"))
        #expect(try Self.path(pattern) == .success("T.mp3"))
        #expect(try Self.path(pattern, discs: 2) == .success("T.mp3"))
        #expect(try Self.path(pattern, disc: 1, discs: 2) == .success("1-T.mp3"))
        #expect(try Self.path(pattern, disc: 2, discs: 2) == .success("2-T.mp3"))
        // There is a second disc, whatever the file says about the total
        #expect(try Self.path(pattern, disc: 2) == .success("2-T.mp3"))
        #expect(try Self.path(pattern, disc: 2, discs: 1) == .success("2-T.mp3"))
    }

    @Test("A folder that has no text is left out")
    func folders() throws {
        let pattern = "{album}/{disc:gt(1)}/{title}"
        #expect(try Self.path(pattern, disc: 1, discs: 1) == .success("A/T.mp3"))
        #expect(try Self.path(pattern, disc: 1, discs: 2) == .success("A/1/T.mp3"))
        // A file needs a name
        #expect(try Self.path("{album}/{disc:gt(1)}", disc: 1) == .success("A/_.mp3"))
    }

    @Test("Without a filter, the total says how many digits a number has")
    func padding() throws {
        #expect(try Self.path("{track}", track: 3) == .success("03.mp3"))
        #expect(try Self.path("{track}", track: 3, tracks: 9) == .success("03.mp3"))
        for (track, text) in [(1, "001"), (99, "099"), (120, "120")] {
            #expect(try Self.path("{track}", track: track, tracks: 120) == .success("\(text).mp3"))
        }
        #expect(try Self.path("{disc}", disc: 2, discs: 3) == .success("2.mp3"))
        #expect(try Self.path("{disc}", disc: 2, discs: 10) == .success("02.mp3"))

        #expect(try Self.path("{track:pad(1)}", track: 3, tracks: 120) == .success("3.mp3"))
        #expect(try Self.path("{track:pad(3)}", track: 3) == .success("003.mp3"))
        #expect(try Self.path("{track:pad(1)}", track: 120) == .success("120.mp3"))
    }

    @Test("Filters go with each other, with text and with other choices")
    func together() throws {
        #expect(
            try Self.path("{ disc : pad(2): gt(1). }{title}", disc: 1, discs: 2)
                == .success("01. T.mp3"))
        #expect(try Self.path(#"{disc:gt(1)\}}{title}"#, disc: 2) == .success("2}T.mp3"))
        #expect(
            try Self.path("{disc:gt(1)-|track:pad(1).}{title}", track: 3) == .success("3.T.mp3"))
        #expect(try Self.path(#"{disc:gt(1)-|"x"}{title}"#, disc: 1) == .success("xT.mp3"))
        // Padding is no condition, so a file with no track is skipped as before
        #expect(
            try Self.path("{track:pad(3)}{title}") == .failure(MissingTags(tags: ["track"])))
    }

    @Test(
        "A wrong filter says what is wrong and where",
        arguments: [
            ("{disc:lt(1)}", .unknownFilter("lt"), 7), ("{disc:}", .unknownFilter(""), 7),
            ("{title:pad(3)}", .filterForOtherTag(.pad, .title), 8),
            ("{year:gt(1)}", .filterForOtherTag(.gt, .year), 7),
            ("{disc:gt}", .filterNumber(.gt), 9), ("{disc:gt()}", .filterNumber(.gt), 9),
            ("{disc:gt(-1)}", .filterNumber(.gt), 9), ("{disc:gt(1000)}", .filterNumber(.gt), 9),
            ("{disc:gt(1", .filterNumber(.gt), 9), ("{disc:gt(٣)}", .filterNumber(.gt), 9),
            ("{track:pad(0)}", .filterNumber(.pad), 11),
            ("{track:pad(99999999999999999999)}", .filterNumber(.pad), 11),
            ("a{disc:", .unclosedBrace, 2), ("a{disc:gt(1)-", .unclosedBrace, 2),
            ("{disc:gt(1)-{title}", .unclosedBrace, 1),
            ("{disc:gt(1)/}{title}", .slashInBraces, 12),
            ("{disc:gt(1)\"-\"}{title}", .quoteAfterFilter, 12),
            (#"{disc:gt(1)\n}"#, .unknownEscape("n"), 12),
        ] as [(String, PathPatternError.Problem, Int)])
    func errors(pattern: String, problem: PathPatternError.Problem, position: Int) {
        #expect(
            PathPattern.parse(pattern, for: .music)
                == .failure(PathPatternError(problem: problem, position: position)))
    }
}

@Suite("Pattern filter properties", .hegel)
struct PatternFilterProperties {
    /// A number with any filters is what a simple model says: `String(format:)` for the digits,
    /// and one comparison for the condition. The pattern reads back as the parts it was
    /// written from.
    @Test(.hegel(testCases: 2_000))
    func numbersFollowTheirFilters() throws {
        try property(reaching: [
            "left out", "wider by the total", "narrower than the default", "one of several",
        ]) { tc in
            let number = try tc.draw(.oneOf(.int(in: 1...12), .int(in: 1...1500)), named: "number")
            let total = try tc.draw(
                .optional(.oneOf(.int(in: 1...12), .int(in: 1...1500))), named: "total")
            let isDisc = try tc.draw(.bool(), named: "is disc")
            let digits = try tc.draw(.optional(.int(in: 1...9)), named: "pad")
            let moreThan = try tc.draw(
                .optional(.oneOf(.int(in: 0...3), .int(in: 0...999))), named: "gt")
            let hasFilter = digits != nil || moreThan != nil
            let suffix =
                try hasFilter
                ? tc.draw(.string(of: .characters("-. a)(#é"), count: 0...4), named: "suffix") : ""

            let filters = [digits.map { ":pad(\($0))" }, moreThan.map { ":gt(\($0))" }]
                .compactMap(\.self)
            let isTurned = try tc.draw(.bool(), named: "is turned")
            let text =
                "{" + (isDisc ? "disc" : "track")
                + (isTurned ? filters.reversed() : filters).joined() + suffix + "}"
            // Letters around the tag, so that nothing is trimmed from the name
            let pattern = try PathPattern.parse("a\(text)z", for: .music).get()
            let tag = FilteredTag(
                tag: isDisc ? .disc : .track, digits: digits, moreThan: moreThan, suffix: suffix)
            #expect(pattern.names == [[.text("a"), .tags([tag], fallback: nil), .text("z")]])

            let least = isDisc ? 1 : 2
            let width = digits ?? max(least, total.map { "\($0)".count } ?? 0)
            let isLeftOut = moreThan.map { number <= $0 && (total ?? 0) <= $0 } ?? false
            let expected = isLeftOut ? "" : String(format: "%0\(width)d", number) + suffix
            let tags =
                isDisc
                ? MusicTags(disc: number, discTotal: total)
                : MusicTags(track: number, trackTotal: total)
            #expect(
                pattern.path(for: MediaFile(name: "x.mp3", modified: nil, tags: .music(tags)))
                    == .success("a\(expected)z.mp3"))

            if isLeftOut { try tc.event("left out") }
            if !isLeftOut, moreThan != nil { try tc.event("one of several") }
            if digits == nil, width > max(least, "\(number)".count) {
                try tc.event("wider by the total")
            }
            if digits == 1, !isDisc, number < 10 { try tc.event("narrower than the default") }
        }
    }
}
