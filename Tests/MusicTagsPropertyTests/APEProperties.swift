// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import HegelTesting
import MediaBytes
import MediaFuzzing
import Testing

@testable import MusicTags

/// The tag at the end of Monkey's Audio and WavPack files
struct APETag: Sendable {
    struct Item: Sendable {
        var name: String
        var flags = 0
        var value: [UInt8]
    }

    var items: [Item]
    var hasHeader = false

    var bytes: [UInt8] {
        let list = items.flatMap { item -> [UInt8] in
            let name = Array(item.name.utf8) + [0]
            return little(item.value.count, 4) + little(item.flags, 4) + name + item.value
        }
        let edge = { (flags: Int) -> [UInt8] in
            Array("APETAGEX".utf8) + little(2000, 4) + little(list.count + 32, 4)
                + little(items.count, 4) + little(flags, 4) + [UInt8](repeating: 0, count: 8)
        }
        return (hasHeader ? edge(0xA000_0000) : []) + list + edge(hasHeader ? 0x8000_0000 : 0)
    }
}

@Suite("APE properties", .hegel)
struct APEProperties {
    private static let names: [Value.Field: [String]] = [
        .title: ["Title"], .artist: ["Artist"], .album: ["Album"],
        .albumArtist: ["Album Artist", "AlbumArtist", "album_artist"],
        .track: ["Track", "TRACKNUMBER"], .disc: ["Disc", "DiscNumber"], .year: ["Year", "date"],
        .genre: ["GENRE"], .composer: ["composer"],
    ]

    private static func items(_ value: Value, _ tc: TestCase) throws -> [APETag.Item] {
        let name = try tc.draw(.element(of: names[value.field] ?? []), named: "name")
        // A second text after a zero, and a picture, which has a flag that says so
        let more = try tc.draw(.element(of: [[], [0] + Array("more".utf8)]), named: "more")
        let picture = try tc.draw(.optional(anyBytes), named: "picture")
        return (picture.map { [APETag.Item(name: name, flags: 0b010, value: $0)] } ?? []) + [
            APETag.Item(name: name, value: Array(value.written.utf8) + more)
        ]
    }

    /// The tag of a Monkey's Audio or WavPack file reads back, with an older tag after it or
    /// without one.
    @Test(.hegel(testCases: 1_500))
    func tagReadsBack() throws {
        try property(reaching: ["APE", "WavPack", "ID3v1 after it", "only ID3v1"]) { tc in
            let values = try tc.draw(Value.list, named: "values")
            let tag = APETag(
                items: try values.flatMap { try Self.items($0, tc) },
                hasHeader: try tc.draw(.bool(), named: "has header"))
            let marker = try tc.draw(.element(of: ["MAC ", "wvpk"]), named: "marker")
            let sound = Array(marker.utf8) + (try tc.draw(.bytes(count: 0...200), named: "sound"))
            let hasOlder = try tc.draw(.bool(), named: "has ID3v1")
            let older = ID3v1Tag(title: [97], year: "1999", track: 0, genre: 17).bytes

            let expected = MusicTags(values)
            let onlyOlder = MusicTags(title: "a", year: 1999, genre: "Rock")
            #expect(
                MusicTags.read(sound + tag.bytes + (hasOlder ? older : []))
                    == .success(expected == MusicTags() && hasOlder ? onlyOlder : expected))
            #expect(MusicTags.read(sound + older) == .success(onlyOlder))

            try tc.event(marker == "wvpk" ? "WavPack" : "APE")
            if hasOlder { try tc.event(expected == MusicTags() ? "only ID3v1" : "ID3v1 after it") }
        }
    }
}

#endif
