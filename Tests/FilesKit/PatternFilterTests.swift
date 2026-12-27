import Foundation
import HegelTesting
import MusicTags
import Testing
import VideoTags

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
            .path(for: MediaFile(name: "a.mp3", modificationDate: nil, tags: .music(tags)))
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

    @Test("Every comparison is with how many the album has, and all of them must be true")
    func comparisons() throws {
        /// Whether a disc of an album with this many has a number
        func has(_ filters: String, _ discs: Int) throws -> Bool {
            try Self.path("{disc:\(filters)}x", disc: 1, discs: discs) != .success("x.mp3")
        }
        for discs in 1...5 {
            #expect(try has("gt(2)", discs) == (discs > 2))
            #expect(try has("lt(3)", discs) == (discs < 3))
            #expect(try has("eq(3)", discs) == (discs == 3))
            #expect(try has("gt(1):lt(4)", discs) == (2...3).contains(discs))
            #expect(try has("lt(2):eq(3)", discs) == false)
        }
        // A file without a disc is not skipped, whatever the condition is
        for filter in ["gt(1)", "lt(2)", "eq(1)"] {
            #expect(try Self.path("{disc:\(filter)-}{title}") == .success("T.mp3"))
        }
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
            ("{disc:ne(1)}", .unknownFilter("ne"), 7), ("{disc:}", .unknownFilter(""), 7),
            ("{title:Caps}", .unknownFilter("Caps"), 8),
            ("{track:lowercase}", .unsupportedFilter(.lowercase, .track), 8),
            ("{title:eq(1)}", .unsupportedFilter(.equalTo, .title), 8),
            ("{title:lowercase()}", .unexpectedFilterValue(.lowercase), 17),
            ("{title:TitleCase(2)}", .unexpectedFilterValue(.titlecase), 17),
            ("{disc:lt(0)}", .invalidFilterNumber(.lessThan), 9),
            ("{disc:eq}", .invalidFilterNumber(.equalTo), 9),
            ("{title:pad(3)}", .unsupportedFilter(.pad, .title), 8),
            ("{year:gt(1)}", .unsupportedFilter(.greaterThan, .year), 7),
            ("{disc:gt}", .invalidFilterNumber(.greaterThan), 9),
            ("{disc:gt()}", .invalidFilterNumber(.greaterThan), 9),
            ("{disc:gt(-1)}", .invalidFilterNumber(.greaterThan), 9),
            ("{disc:gt(1000)}", .invalidFilterNumber(.greaterThan), 9),
            ("{disc:gt(1", .invalidFilterNumber(.greaterThan), 9),
            ("{disc:gt(٣)}", .invalidFilterNumber(.greaterThan), 9),
            ("{track:pad(0)}", .invalidFilterNumber(.pad), 11),
            ("{track:pad(99999999999999999999)}", .invalidFilterNumber(.pad), 11),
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

@Suite("Letter cases in a pattern")
struct LetterCaseTests {
    @Test(
        "Each word starts with a capital, and other capitals stay unless all letters are capitals",
        arguments: [
            ("hells bells", "Hells Bells"), ("HELLS BELLS", "Hells Bells"),
            ("Hells Bells", "Hells Bells"), ("DJ shadow", "DJ Shadow"),
            ("live at the BBC", "Live At The BBC"), ("mcCartney", "McCartney"),
            ("DON'T STOP", "Don't Stop"), ("don\u{2019}t", "Don\u{2019}t"),
            ("'til dawn", "'Til Dawn"),
            ("R.E.M.", "R.E.M."), ("semi-charmed (live)", "Semi-Charmed (Live)"), ("2pac", "2pac"),
            ("ágætis byrjun", "Ágætis Byrjun"), ("e\u{301}t\u{E9}", "\u{C9}t\u{E9}"),
            ("ßa", "Ssa"), ("ǆ", "ǅ"), ("林檎の唄", "林檎の唄"), ("", ""), (" - ", " - "),
        ])
    func titlecase(text: String, expected: String) {
        #expect(LetterCase.title.applied(to: text) == expected)
    }

    @Test("The filters work with any text, in any spelling, and leave the text around them")
    func inPattern() throws {
        let tags = MusicTags(title: "hells BELLS", artist: "AC DC", genre: "Rock")
        let file = MediaFile(name: "Rip One.mp3", modificationDate: nil, tags: .music(tags))
        for (pattern, path) in [
            ("{title:TitleCase}", "Hells BELLS"), ("{title:lowercase}", "hells bells"),
            ("{title:UPPERCASE}", "HELLS BELLS"), ("{file:lowercase}", "rip one"),
            ("{ artist : lowercase (Live)}x", "ac dc (Live)x"),
            ("{artist:lowercase(Live)}x", "ac dc(Live)x"),
            ("{composer:uppercase|genre:uppercase - }{title:lowercase}", "ROCK - hells bells"),
            ("{composer:uppercase|\"none\"}", "none"),
            // From left to right
            ("{title:uppercase:lowercase}", "hells bells"),
            ("{title:lowercase:titlecase}", "Hells Bells"),
        ] {
            let result = try PathPattern.parse(pattern, for: .music).get().path(for: file)
            #expect(result == .success(path + ".mp3"), "\(pattern)")
        }
        // A text filter is no condition
        #expect(
            try PathPattern.parse("{composer:lowercase}", for: .music).get().path(for: file)
                == .failure(MissingTags(tags: ["composer"])))
    }

    /// A volume that takes both cases as one name has the file already
    @Test("A new letter case alone copies nothing on a volume that ignores case")
    func otherCase() async throws {
        let photo = Photo(date: "2026:03:04 05:06:07").data
        try await Sides.with(left: ["a.jpg": photo], right: ["2026/a.jpg": photo]) { sides in
            for deletions in [false, true] {
                let results = await sides.sync(
                    try PathPatterns.image("{year}/{file:uppercase}"), deletions: deletions,
                    dryRun: true)
                if Trees.caseInsensitive {
                    #expect(results.isEmpty)
                } else {
                    let copies = results.operations.filter { $0.type == .copy }
                    #expect(copies.map(\.newPath) == ["2026/A.jpg"])
                    #expect(copies.map(\.existingPath) == ["2026/a.jpg"])
                }
            }
        }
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
            "one of few", "one of exactly as many",
        ]) { tc in
            let number = try tc.draw(.oneOf(.int(in: 1...12), .int(in: 1...1500)), named: "number")
            let name = try tc.draw(
                .element(of: [PathTag.track, .disc, .season, .episode]), named: "tag")
            // Videos have no totals, and no conditions
            let isOfMusic = [.track, .disc].contains(name)
            let digits = try tc.draw(.optional(.int(in: 1...9)), named: "pad")
            var total: Int?
            var (moreThan, lessThan, exactly): (Int?, Int?, Int?)
            if isOfMusic {
                total = try tc.draw(
                    .optional(.oneOf(.int(in: 1...12), .int(in: 1...1500))), named: "total")
                moreThan = try tc.draw(
                    .optional(.oneOf(.int(in: 0...3), .int(in: 0...999))), named: "gt")
                lessThan = try tc.draw(
                    .optional(.oneOf(.int(in: 1...12), .int(in: 1...999))), named: "lt")
                exactly = try tc.draw(
                    .optional(
                        .element(of: [min(number, 999), min(max(number, total ?? 1), 999), 1])),
                    named: "eq")
            }
            let hasFilter = [digits, moreThan, lessThan, exactly].contains { $0 != nil }
            let suffix =
                try hasFilter
                ? tc.draw(.string(of: .characters("-. a)(#é"), count: 0...4), named: "suffix") : ""

            let filters = [
                digits.map { ":pad(\($0))" }, moreThan.map { ":gt(\($0))" },
                lessThan.map { ":lt(\($0))" }, exactly.map { ":eq(\($0))" },
            ]
            .compactMap(\.self)
            let isTurned = try tc.draw(.bool(), named: "is turned")
            let text =
                "{\(name.rawValue)"
                + (isTurned ? filters.reversed() : filters).joined() + suffix + "}"
            // Letters around the tag, so that nothing is trimmed from the name
            let kind: MediaKind = isOfMusic ? .music : .video
            let pattern = try PathPattern.parse("a\(text)z", for: kind).get()
            let tag = FilteredTag(
                tag: name, digits: digits, moreThan: moreThan, lessThan: lessThan,
                exactly: exactly, suffix: suffix)
            #expect(pattern.names == [[.text("a"), .tags([tag], fallback: nil), .text("z")]])

            let least = name == .disc ? 1 : 2
            let width = digits ?? max(least, total.map { "\($0)".count } ?? 0)
            let many = max(number, total ?? 0)
            let isLeftOut =
                many <= moreThan ?? -1 || many >= lessThan ?? .max || many != exactly ?? many
            let expected = isLeftOut ? "" : String(format: "%0\(width)d", number) + suffix
            let tags: MediaTags =
                switch name {
                    case .disc: .music(MusicTags(disc: number, discTotal: total))
                    case .season: .video(VideoTags(season: number))
                    case .episode: .video(VideoTags(episode: number))
                    default: .music(MusicTags(track: number, trackTotal: total))
                }
            let fileExtension = isOfMusic ? "mp3" : "mp4"
            #expect(
                pattern.path(
                    for: MediaFile(name: "x.\(fileExtension)", modificationDate: nil, tags: tags))
                    == .success("a\(expected)z.\(fileExtension)"))

            if isLeftOut { try tc.event("left out") }
            if !isLeftOut, moreThan != nil { try tc.event("one of several") }
            if !isLeftOut, lessThan != nil { try tc.event("one of few") }
            if !isLeftOut, exactly != nil { try tc.event("one of exactly as many") }
            if digits == nil, width > max(least, "\(number)".count) {
                try tc.event("wider by the total")
            }
            if digits == 1, name != .disc, number < 10 { try tc.event("narrower than the default") }
        }
    }

    /// `titlecase` changes nothing but the case of letters, and gives each word a capital. It
    /// changes a letter inside a word only if all letters are capitals. A second time changes
    /// nothing, unless the first made the text all capitals: `aB` is `AB`.
    @Test(.hegel(testCases: 2_000))
    func titlecaseIsStable() throws {
        try property(reaching: ["all capitals", "kept a capital", "has an apostrophe"]) { tc in
            let text = try tc.draw(
                .string(of: .characters("abAB éÉ'\u{2019}-.(1唄"), count: 0...12), named: "text")
            let titled = LetterCase.title.applied(to: text)
            #expect(titled.lowercased() == text.lowercased())
            if titled != titled.uppercased() {
                #expect(LetterCase.title.applied(to: titled) == titled)
            }

            let isAllCapitals = text == text.uppercased()
            for (index, letter) in titled.enumerated() where letter.isLetter {
                let before = titled.prefix(index).reversed().first { $0 != "'" && $0 != "\u{2019}" }
                if before.map({ $0.isLetter || $0.isNumber }) ?? false {
                    let own = Array(text)[index]
                    #expect(letter == (isAllCapitals ? Character(own.lowercased()) : own))
                    if letter.isUppercase { try tc.event("kept a capital") }
                } else {
                    #expect(!letter.isLowercase)
                }
            }
            if isAllCapitals, text != text.lowercased() { try tc.event("all capitals") }
            if text.contains("'") { try tc.event("has an apostrophe") }
        }
    }
}
