// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import HegelTesting
import MediaFuzzing
import Testing

@testable import MusicTags

@Suite("M4A properties", .hegel)
struct M4AProperties {
    private static let names: [Value.Field: String] = [
        .title: "©nam", .artist: "©ART", .album: "©alb", .albumArtist: "aART", .year: "©day",
        .genre: "©gen", .composer: "©wrt",
    ]

    /// The item of a value. The track and the disc are numbers, and `number` says which.
    private static func item(_ value: Value, _ tc: TestCase) throws -> [UInt8] {
        let number = MusicTags([value])
        switch value.field {
            case .track:
                return MovieFile.item(
                    "trkn", type: 0,
                    big(number.track ?? 0, 4) + big(number.trackTotal ?? 0, 2)
                        + [0, 0])
            case .disc:
                // Some programs leave the count out
                let count = number.discTotal.map { big($0, 2) } ?? []
                return MovieFile.item("disk", type: 0, big(number.disc ?? 0, 4) + count)
            default:
                let name = names[value.field] ?? ""
                let isUTF16 = try tc.draw(.bool(probability: 0.2), named: "is UTF-16")
                return isUTF16
                    ? MovieFile.item(name, type: 2, value.written.utf16.flatMap { big(Int($0), 2) })
                    : MovieFile.item(name, Array(value.written.utf8))
        }
    }

    /// The items of a file read back, wherever the box with them is and however it is written.
    @Test(.hegel(testCases: 1_500))
    func itemsReadBack() throws {
        try property(reaching: ["at the start", "at the end", "QuickTime", "picture"]) { tc in
            let file = try tc.draw(MovieFile.any, named: "file")
            let values = try tc.draw(Value.list, named: "values")
            let picture = try tc.draw(.optional(anyBytes), named: "picture")
            let before =
                (picture.map { [MovieFile.item("covr", type: 13, $0)] } ?? [])
                // An item without a value, and one with a name of its own
                + [box("©too", []), box("----", box("name", [0, 0, 0, 0]))]
            let items = try before + values.map { try Self.item($0, tc) }

            let bytes = file.bytes(brand: "M4A ", file.userData(items: items))
            #expect(MusicTags.read(bytes) == .success(MusicTags(values)))
            try tc.event(file.isMovieFirst ? "at the start" : "at the end")
            if !file.hasVersion { try tc.event("QuickTime") }
            if picture != nil { try tc.event("picture") }
        }
    }

    /// The long names that FFmpeg and programs from Apple write in a box of their own read back.
    /// The short names of iTunes come before them.
    @Test(.hegel(testCases: 1_000))
    func longNamesReadBack() throws {
        let names: [Value.Field: [String]] = [
            .title: ["title"], .artist: ["artist"], .album: ["album"],
            .albumArtist: ["album_artist", "albumartist"], .track: ["track"], .disc: ["disc"],
            .year: ["date", "year", "creationdate"], .genre: ["genre"], .composer: ["composer"],
        ]
        try property(reaching: ["as FFmpeg", "as Apple", "in the user data", "both"]) { tc in
            let file = try tc.draw(MovieFile.any, named: "file")
            let values = try tc.draw(Value.list, named: "values")
            let hasPrefix = try tc.draw(.bool(), named: "has a prefix")
            let written = try values.map { value in
                let name = try tc.draw(.element(of: names[value.field] ?? []), named: "name")
                return (
                    name: (hasPrefix ? "com.apple.quicktime." : "") + name,
                    value: Array(value.written.utf8)
                )
            }
            let other = [(name: "session_id", value: [UInt8]("TITLE".utf8))]
            let list = file.keyed(other + written)
            let isInUserData = try tc.draw(.bool(), named: "is in the user data")
            let hasTitle = try !isInUserData && tc.draw(.bool(), named: "has a title of iTunes")
            let items = file.userData(items: [MovieFile.item("©nam", [97])])

            var expected = MusicTags(values)
            if hasTitle { expected.title = "a" }
            let bytes = file.bytes(
                brand: "M4A ",
                isInUserData ? box("udta", list) : list + (hasTitle ? items : []))
            #expect(MusicTags.read(bytes) == .success(expected))
            try tc.event(hasPrefix ? "as Apple" : "as FFmpeg")
            if isInUserData { try tc.event("in the user data") }
            if hasTitle { try tc.event("both") }
        }
    }

    /// The genres of ID3v1 have numbers, which start at one here. A name goes before a number.
    @Test(.hegel(testCases: 300))
    func genreNumbers() throws {
        try property(reaching: ["name", "number", "none"]) { tc in
            let number = try tc.draw(.int(in: 0...300), named: "number")
            let hasName = try tc.draw(.bool(probability: 0.3), named: "has name")
            let items =
                [MovieFile.item("gnre", type: 0, big(number, 2))]
                + (hasName ? [MovieFile.item("©gen", [97])] : [])
            let file = MovieFile()
            let genre = hasName ? "a" : ID3Genre.name(at: number - 1)
            #expect(
                MusicTags.read(file.bytes(brand: "M4A ", file.userData(items: items)))
                    == .success(MusicTags(genre: genre)))
            try tc.event(hasName ? "name" : genre == nil ? "none" : "number")
        }
    }
}

#endif
