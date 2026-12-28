// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import HegelTesting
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

    private var list: [UInt8] {
        items.flatMap { item -> [UInt8] in
            let name = Array(item.name.utf8) + [0]
            return little(item.value.count, 4) + little(item.flags, 4) + name + item.value
        }
    }

    /// The tag with one more item, so that `TAG` in its first name is where the `TAG` of an
    /// ID3v1 tag is: 128 bytes before the end. Nil if it is longer already.
    var asLongAsID3v1: APETag? {
        let list = 128 + 3 - 2 * 32
        let filling = list - self.list.count - 8 - 2
        guard filling >= 0 else {
            return nil
        }
        let item = Item(name: "x", value: [UInt8](repeating: 65, count: filling))
        return APETag(items: items + [item], hasHeader: true)
    }

    var bytes: [UInt8] {
        let list = list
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
        .track: ["Track", "TRACKNUMBER"], .trackTotal: ["TrackTotal", "TOTALTRACKS"],
        .disc: ["Disc", "DiscNumber"], .discTotal: ["DISCTOTAL", "TotalDiscs"],
        .year: ["Year", "date"],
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

    /// The tag of a Monkey's Audio, WavPack or MP3 file reads back, with an older tag after it or
    /// without one.
    @Test(.hegel(testCases: 1_500))
    func tagReadsBack() throws {
        try property(
            reaching: [
                "APE", "WavPack", "MP3", "MP3 with ID3v2", "ID3v1 after it", "only ID3v1",
                "as long as ID3v1", "damaged",
            ]
        ) { tc in
            let values = try tc.draw(Value.listWithTotals, named: "values")
            var tag = APETag(
                items: try values.flatMap { try Self.items($0, tc) },
                hasHeader: try tc.draw(.bool(), named: "has header"))
            if try tc.draw(.bool(probability: 0.2), named: "is as long as ID3v1"),
                let longer = tag.asLongAsID3v1
            {
                tag = longer
                try tc.event("as long as ID3v1")
            }
            // The version 3.99 comes after the marker of Monkey's Audio. The ID3v2 tag has no
            // values, so it does not count.
            let other = ID3Tag(version: 4, frames: [.init(name: "TSSE", content: [3, 120])])
            let (kind, start) = try tc.draw(
                .element(of: [
                    ("APE", Array("MAC ".utf8) + little(3_990, 2)), ("WavPack", Array("wvpk".utf8)),
                    ("MP3", sound),
                    ("MP3 with ID3v2", other.bytes + sound),
                ]), named: "kind")
            let file = start + (try tc.draw(.bytes(count: 0...200), named: "sound"))
            let hasOlder = try tc.draw(.bool(), named: "has ID3v1")
            let older = ID3v1Tag(
                title: [97], artist: [], album: [], year: "1999", track: 0, genre: 17
            ).bytes

            let expected = MusicTags(values)
            let onlyOlder = MusicTags(title: "a", year: 1999, genre: "Rock")
            #expect(
                MusicTags.read(file + tag.bytes + (hasOlder ? older : []))
                    == .success(expected == MusicTags() && hasOlder ? onlyOlder : expected))
            #expect(MusicTags.read(file + older) == .success(onlyOlder))

            // A size that is too large, 20 bytes before the end. The older tag still counts.
            var damaged = tag.bytes
            damaged[damaged.count - 18] = 0x7F
            #expect(MusicTags.read(file + damaged) == .failure(.damaged))
            #expect(MusicTags.read(file + damaged + older) == .success(onlyOlder))

            try tc.event("damaged")
            try tc.event(kind)
            if hasOlder { try tc.event(expected == MusicTags() ? "only ID3v1" : "ID3v1 after it") }
        }
    }
}

#endif
