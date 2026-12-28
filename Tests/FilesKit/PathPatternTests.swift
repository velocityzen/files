import BytesReader
import Foundation
import HegelTesting
import ImageTags
import MusicTags
import Testing
import VideoTags

@testable import FilesKit

@Suite("Path pattern")
struct PathPatternTests {
    static let photo = MediaFile(
        name: "IMG_0001.JPG", modificationDate: Date(timeIntervalSince1970: 1_767_225_599),
        tags: .image(
            ImageTags(
                captureDate: CaptureDate("2026:03:04 05:06:07"), cameraMake: "Canon",
                cameraModel: "EOS R5",
                lens: "RF 24-70mm F2.8")))
    static let song = MediaFile(
        name: "03.flac", modificationDate: nil,
        tags: .music(
            MusicTags(
                title: "AC/DC: Live?", artist: "Artist", album: "Album", track: 3, disc: 1,
                year: 987)))
    static let episode = MediaFile(
        name: "a.b.mkv", modificationDate: nil,
        tags: .video(VideoTags(title: "Pilot", show: "Show", season: 1, episode: 112)))

    static func path(_ pattern: String, _ file: MediaFile) throws -> Result<String, MissingTags> {
        let kind: MediaKind =
            switch file.tags {
                case .image: .image
                case .music: .music
                case .video: .video
            }
        return try PathPattern.parse(pattern, for: kind).get().path(for: file)
    }

    @Test(
        "A pattern gives the path that its parts say",
        arguments: [
            ("{year}/{year}-{month}-{day}/{file}", photo, "2026/2026-03-04/IMG_0001.JPG"),
            (
                "{hour}{minute}{second} {make} {camera} {lens}", photo,
                "050607 Canon EOS R5 RF 24-70mm F2.8.JPG"
            ),
            // One second before midnight in UTC
            ("{modified_year}{modified_month}{modified_day}", photo, "20251231.JPG"),
            (
                "{album_artist|artist}/{year} - {album}/{disc}-{track} {title}", song,
                "Artist/0987 - Album/1-03 AC_DC_ Live_.flac"
            ),
            (
                "{show}/Season {season}/S{season}E{episode} {title}", episode,
                "Show/Season 01/S01E112 Pilot.mkv"
            ),
            ("{file}", episode, "a.b.mkv"),
            ("{genre|composer|\"Other\"}/{title}", song, "Other/AC_DC_ Live_.flac"),
            ("{ genre | \"\" }{title}", song, "AC_DC_ Live_.flac"),
            (##"\{\}\\\"\#{file}"##, photo, "{}__#IMG_0001.JPG"),
            ("{genre|\"a \\\" b\"}", song, "a _ b.flac"),
            ("Photos/All", photo, "Photos/All.JPG"),
        ])
    func paths(pattern: String, file: MediaFile, expected: String) throws {
        #expect(try Self.path(pattern, file) == .success(expected))
    }

    @Test("Tags with no value are named as the pattern has them, each once")
    func missing() throws {
        let missing = try #require(throws: MissingTags.self) {
            try Self.path("{genre|composer}/{album_artist}/{album_artist} {title}", Self.song).get()
        }
        #expect(missing.tags == ["genre|composer", "album_artist"])
        #expect(
            missing.localizedDescription == "no value for {genre|composer}, {album_artist}")
    }

    @Test(
        "A wrong pattern says what is wrong and where",
        arguments: [
            ("", .empty, 1),
            ("{yaer}/{file}", .unknownTag("yaer", .image), 2),
            ("{file}/{album}", .unknownTag("album", .image), 9),
            ("{}", .missingTag, 2), ("{year|}", .missingTag, 7), ("{\"a\"}", .missingTag, 1),
            ("a{year", .unclosedBrace, 2), ("a{", .unclosedBrace, 2),
            ("a}", .unopenedBrace, 2),
            ("{year|\"a}", .unclosedQuote, 7),
            ("{\"a\"|year}", .textNotLast, 5), ("{year|\"a\"b}", .textNotLast, 10),
            (#"a\n"#, .unknownEscape("n"), 2),
            ("/{file}", .emptyName, 1), ("a//{file}", .emptyName, 3), ("a/ /b", .emptyName, 3),
            ("../{file}", .hiddenName, 1), ("a/./{file}", .hiddenName, 3),
            ("a/.{file}", .hiddenName, 3), (" .a", .hiddenName, 1),
            ("{year/{month}", .slashInBraces, 6), ("{year|\"a/b\"}", .slashInBraces, 9),
            ("{year}/", .slashAtEnd, 7),
        ] as [(String, PathPatternError.Problem, Int)])
    func errors(pattern: String, problem: PathPatternError.Problem, position: Int) {
        #expect(
            PathPattern.parse(pattern, for: .image)
                == .failure(PathPatternError(problem: problem, position: position)))
    }

    @Test("A name that a tag would hide gets an underscore, and a long one is cut")
    func unsafeNames() throws {
        var file = Self.song
        file = MediaFile(
            name: ".files", modificationDate: nil,
            tags: .music(MusicTags(title: String(repeating: "é", count: 200), artist: "..")))
        #expect(try Self.path("{artist}/{file}", file) == .success("_/_files"))
        let long = MediaFile(name: "a.flac", modificationDate: nil, tags: file.tags)
        #expect(
            try Self.path("{title}", long)
                == .success(String(repeating: "é", count: 125) + ".flac"))
    }

    @Test("A name never joins the slash next to it into one character")
    func slashesStayApart() throws {
        let file = MediaFile(
            name: "a.mp3", modificationDate: nil,
            tags: .music(MusicTags(title: "\u{301}e", artist: "a\u{0D4E}", album: "\u{0D4E}")))
        #expect(
            try Self.path("{artist}/{album}/{title}/{title}", file)
                == .success("a/_/_\u{301}e/_\u{301}e.mp3"))
        // The last letter also where a dot at the start was replaced
        let hidden = MediaFile(name: ".\u{0D4E}.mp3", modificationDate: nil, tags: file.tags)
        #expect(try Self.path("{file}/{file}", hidden) == .success("_/_.mp3"))
    }

    @Test("The kind comes from the extension in any case")
    func kinds() {
        #expect(MediaKind(fileName: "IMG_1.JPG") == .image)
        #expect(MediaKind(fileName: "\u{0D4E}.jpg") == .image)
        #expect(MediaKind(fileName: "jpg") == nil)
        #expect(MediaKind(fileName: "notes.txt") == nil)
        // The same container can have music or a video
        #expect(MediaKind(fileName: "song.m4a") == .music)
        #expect(MediaKind(fileName: "song.m4p") == .music)
        #expect(MediaKind(fileName: "film.mp4") == .video)
    }

    @Test("Each extension belongs to one kind")
    func extensionsOfKinds() {
        let all = MediaKind.allCases.flatMap(\.fileExtensions)
        #expect(Set(all).count == all.count)
        #expect(all.allSatisfy { $0 == $0.lowercased() && !$0.contains(".") })
    }
}

// MARK: - Properties

@Suite("Path pattern properties", .hegel)
struct PathPatternProperties {
    /// Text full of what a file name can't hold, or can't begin or end with
    static let wild: Gen<String> = .oneOf(
        .string(of: .characters("a. /\\:*?\"<>|"), count: 0...12),
        .string(of: .characters("e\u{301}\u{200D}\u{FEFF}\u{0D4E}각ᄀ\u{1161}/.\n😀"), count: 0...12),
        .element(of: [".", "..", ".files", ".filesignore", "/", "~", "CON", ""]),
        .string(count: 0...40),
        Hegel.zip(Gen.string(of: .characters("aé😀 ."), count: 1...4), Gen.int(in: 1...120))
            .map { String(repeating: $0, count: $1) })

    /// Only a file with a known extension gets a path, so there is always one of those
    private static func extensions(of kind: MediaKind) -> [String] {
        switch kind {
            case .image: [".jpg", ".HEIC"]
            case .music: [".mp3", ".FLAC"]
            case .video: [".mp4", ".MKV"]
        }
    }

    private static func tags(of kind: MediaKind) -> Gen<MediaTags> {
        let text = Gen<String?>.optional(wild)
        let number = Gen<Int?>.optional(.oneOf(.int(in: 0...120), .int()))
        let captured = Gen<Int?>.optional(.int(in: 1...253_402_300_799))
            .map { $0.flatMap(CaptureDate.init(secondsSince1970:)) }
        return Gen { tc in
            switch kind {
                case .image:
                    .image(
                        ImageTags(
                            captureDate: try tc.draw(captured, named: "captured"),
                            cameraMake: try tc.draw(text, named: "make"),
                            cameraModel: try tc.draw(text, named: "camera"),
                            lens: try tc.draw(text, named: "lens")))
                case .music:
                    .music(
                        MusicTags(
                            title: try tc.draw(text, named: "title"),
                            artist: try tc.draw(text, named: "artist"),
                            album: try tc.draw(text, named: "album"),
                            track: try tc.draw(number, named: "track"),
                            trackTotal: try tc.draw(number, named: "track total"),
                            disc: try tc.draw(number, named: "disc"),
                            discTotal: try tc.draw(number, named: "disc total"),
                            year: try tc.draw(number, named: "year")))
                case .video:
                    .video(
                        VideoTags(
                            title: try tc.draw(text, named: "title"),
                            show: try tc.draw(text, named: "show"),
                            season: try tc.draw(number, named: "season"),
                            episode: try tc.draw(number, named: "episode"),
                            captureDate: try tc.draw(captured, named: "captured"),
                            cameraMake: try tc.draw(text, named: "make"),
                            cameraModel: try tc.draw(text, named: "camera")))
            }
        }
    }

    static func files(of kind: MediaKind) -> Gen<MediaFile> {
        Gen { tc in
            let name = try tc.draw(wild, named: "name")
            return MediaFile(
                name: name + (try tc.draw(.element(of: extensions(of: kind)), named: "extension")),
                modificationDate: try tc.draw(.optional(.int(in: -99_999_999_999...99_999_999_999)))
                    .map { Date(timeIntervalSince1970: Double($0)) },
                tags: try tc.draw(tags(of: kind)))
        }
    }

    /// What is wrong with a path that would be put in a folder, if anything
    static func problem(_ path: String) -> String? {
        for name in path.split(separator: "/", omittingEmptySubsequences: false) {
            if name.isEmpty { return "an empty name" }
            if name.unicodeScalars.first == "." { return "a hidden name" }
            if name.utf8.count > 255 { return "a name of \(name.utf8.count) bytes" }
            if name.utf8.contains(0) || name.contains("\\") { return "an unsafe character" }
            if Array(name.utf8) != Array(name.precomposedStringWithCanonicalMapping.utf8) {
                return "a name that is not composed"
            }
        }
        return path.isEmpty ? "no name" : nil
    }

    /// Any text that parses as a pattern gives, for any file of any kind, a path that stays
    /// inside the folder it is in, with no empty, hidden or too long name, the same on every
    /// call. Text that doesn't parse has its problem at a character that is there, or at the end.
    @Test(.hegel(testCases: 4_000), arguments: MediaKind.allCases)
    func anyPatternGivesSafePaths(kind: MediaKind) throws {
        // Without a condition for discs or tracks, a folder is almost never left out
        try property(
            reaching: ["path", "folders", "missing", "wrong pattern"]
                + (kind == .music ? ["folder left out"] : [])
        ) { tc in
            let tags = PathTag.tags(of: kind).map { "{\($0.rawValue)}" }
            let ofKind =
                switch kind {
                    case .image: ["{lens|\"x\"}", "{lens|camera}", "{month:pad(3)}"]
                    case .music:
                        [
                            "{album|\"x\"}", "{genre|title}", "{disc:gt(1)-}", "{track:pad(3)}",
                            "{disc:pad(2):gt(1) }",
                        ]
                    case .video: ["{show|\"x\"}", "{show|title}", "{episode:pad(3)}"]
                }
            let first = tags[0].dropLast()
            let piece = Gen<String>.oneOf(
                .element(
                    of: tags + ofKind + [
                        "/", "a", ".", " ", ":gt(1)", "(", ":", "\\{", "{", "}", "|", "\"", "\\",
                    ]),
                .element(
                    of: [tags[0], "\(first)|\"..\"}", "/", "{file}"]
                        + (kind == .music ? ["{disc:gt(999)}/"] : [])),
                Self.wild)
            let text = try tc.draw(.array(of: piece, count: 0...7), named: "pattern").joined()
            let file = try tc.draw(Self.files(of: kind), named: "file")
            switch PathPattern.parse(text, for: kind) {
                case .failure(let error):
                    #expect((1...text.count + 1).contains(error.position))
                    try tc.event("wrong pattern")
                case .success(let pattern):
                    // The example of `files check` has a value for every tag
                    #expect(pattern.example.flatMap(Self.problem) == nil)
                    #expect(pattern.example != nil)
                    switch pattern.path(for: file) {
                        case .failure(let missing):
                            #expect(!missing.tags.isEmpty)
                            try tc.event("missing")
                        case .success(let path):
                            #expect(Self.problem(path) == nil, "\(path.debugDescription)")
                            #expect(pattern.path(for: file) == .success(path))
                            // Only a folder can have no text, and then it is left out
                            let count = path.split(separator: "/").count
                            #expect((1...pattern.names.count).contains(count))
                            try tc.event("path")
                            if count < pattern.names.count { try tc.event("folder left out") }
                            if pattern.names.count > 1 { try tc.event("folders") }
                    }
            }
        }
    }

    /// A pattern written from its parts reads back as those parts, whatever text is between
    /// the tags, and fills in with the first tag that has a value, or the text in quotes.
    @Test(.hegel(testCases: 2_000))
    func partsReadBack() throws {
        try property(reaching: ["second tag", "text in quotes", "missing", "filled"]) { tc in
            // Safe in a file name, so the path shows each part as it is
            let word = Gen<String>.string(of: .characters("ab{}#é"), count: 1...4)
            let values: [PathTag: String?] = [
                .title: try tc.draw(.optional(word), named: "title"),
                .artist: try tc.draw(.optional(word), named: "artist"),
                .album: try tc.draw(.optional(word), named: "album"),
            ]
            let part = Gen<PathPattern.Part> { tc in
                if try tc.draw(.bool()) { return .text(try tc.draw(word)) }
                return .tags(
                    try tc.draw(.array(of: .element(of: [.title, .artist, .album]), count: 1...3))
                        .map { FilteredTag(tag: $0) },
                    fallback: try tc.draw(.optional(word)))
            }
            let drawn = try tc.draw(
                .array(of: .array(of: part, count: 1...4), count: 1...3), named: "names")
            // Two texts in a row read as one
            let names = drawn.map { parts in
                parts.reduce(into: [PathPattern.Part]()) { result, part in
                    if case .text(let text) = part, case .text(let before) = result.last {
                        result[result.count - 1] = .text(before + text)
                    } else {
                        result.append(part)
                    }
                }
            }
            let escape = { (text: String) in
                text.map { "{}#".contains($0) ? "\\\($0)" : "\($0)" }.joined()
            }
            let written = names.map { parts in
                parts.map { part in
                    switch part {
                        case .text(let text): escape(text)
                        case .tags(let tags, let fallback):
                            "{"
                                + (tags.map(\.tag.rawValue)
                                + (fallback.map { ["\"\(escape($0))\""] } ?? []))
                                .joined(separator: "|") + "}"
                    }
                }
                .joined()
            }
            .joined(separator: "/")

            let pattern = try PathPattern.parse(written, for: .music).get()
            #expect(pattern.names == names)
            #expect(pattern.description == written)

            var isMissing = false
            let expected = try names.map { parts in
                try parts.map { part in
                    guard case .tags(let tags, let fallback) = part else {
                        guard case .text(let text) = part else { return "" }
                        return text
                    }
                    for (index, tag) in tags.enumerated() {
                        if let value = values[tag.tag] ?? nil {
                            if index > 0 { try tc.event("second tag") }
                            return value
                        }
                    }
                    if fallback == nil { isMissing = true } else { try tc.event("text in quotes") }
                    return fallback ?? ""
                }
                .joined()
            }
            .joined(separator: "/")
            let song = MediaFile(
                name: "x.mp3", modificationDate: nil,
                tags: .music(
                    MusicTags(
                        title: values[.title] ?? nil, artist: values[.artist] ?? nil,
                        album: values[.album] ?? nil)))
            let path = pattern.path(for: song)
            #expect((try? path.get()) == (isMissing ? nil : expected + ".mp3"))
            try tc.event(isMissing ? "missing" : "filled")
        }
    }
}
