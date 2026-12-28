// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import Foundation
import HegelTesting
import Testing

@testable import MusicTags

@Suite("Vorbis comments properties", .hegel)
struct VorbisProperties {
    private static let names: [Value.Field: [String]] = [
        .title: ["TITLE"], .artist: ["ARTIST"], .album: ["ALBUM"],
        .albumArtist: ["ALBUMARTIST", "ALBUM ARTIST", "ALBUM_ARTIST"],
        .track: ["TRACKNUMBER", "TRACK", "TRACKNUM"], .trackTotal: ["TRACKTOTAL", "TOTALTRACKS"],
        .disc: ["DISCNUMBER", "DISC"], .discTotal: ["DISCTOTAL", "TOTALDISCS"],
        .year: ["DATE", "YEAR"],
        .genre: ["GENRE"], .composer: ["COMPOSER"],
    ]

    /// Comments that mean nothing to the reader
    private static let other: Gen<String> = .element(of: [
        "COMMENT=x", "no equals sign", "", "=", "TITLESORT=b",
        "METADATA_BLOCK_PICTURE=" + String(repeating: "/9", count: 900),
    ])

    private static func block(_ values: [Value], _ tc: TestCase) throws -> [UInt8] {
        let comments = try values.flatMap { value in
            let name = try tc.draw(.element(of: names[value.field] ?? []), named: "name")
            let isSmall = try tc.draw(.bool(), named: "is small")
            let comment = (isSmall ? name.lowercased() : name) + "=" + value.written
            // If the first means something, another of its name does not count
            let isTwice = try tc.draw(.bool(probability: 0.2), named: "is twice")
            let second = isTwice && MusicTags([value]) != MusicTags() ? [name + "=other 9999"] : []
            return [comment] + second
                + (try tc.draw(.array(of: other, count: 0...1), named: "other"))
        }
        return VorbisBlock(comments: comments).bytes
    }

    /// Comments in a FLAC file, whatever blocks are around them, read back as they were.
    @Test(.hegel(testCases: 1_000))
    func flacReadsBack() throws {
        try property(reaching: ["many values", "blocks before"]) { tc in
            let values = try tc.draw(Value.listWithTotals, named: "values")
            let others = Gen<[(type: UInt8, content: [UInt8])]>.array(
                of: Hegel.zip(Gen<UInt8>.element(of: [1, 2, 3, 6]), anyBytes).map { ($0, $1) },
                count: 0...3)
            let before = try tc.draw(others, named: "before")
            let file = FLACFile(
                blocks: before + [(4, try Self.block(values, tc))]
                    + (try tc.draw(others, named: "after")))
            #expect(MusicTags.read(file.bytes) == .success(MusicTags(values)))
            // An older tag at the end counts only if there are no comments
            let older = ID3v1Tag(
                title: [97], artist: [], album: [], year: "", track: 0, genre: 255)
            let expected = MusicTags(values)
            #expect(
                MusicTags.read(file.bytes + older.bytes)
                    == .success(expected == MusicTags() ? MusicTags(title: "a") : expected))
            if values.count >= 6 { try tc.event("many values") }
            if !before.isEmpty { try tc.event("blocks before") }
        }
    }

    /// Comments in an Ogg file, however it is cut into pages, read back as they were.
    @Test(.hegel(testCases: 2_000))
    func oggReadsBack() throws {
        try property(
            reaching: [
                "vorbis", "opus", "flac", "over pages", "another stream", "streams before",
            ]
        ) { tc in
            let values = try tc.draw(Value.listWithTotals, named: "values")
            let video = Gen<[UInt8]>.element(of: [
                Array("fishead\0".utf8) + [3, 0], [0x80] + Array("theora".utf8) + [3, 2, 1], [],
                [1],
            ])
            let file = OggFile(
                codec: try tc.draw(.element(of: OggFile.Codec.allCases), named: "codec"),
                comments: try Self.block(values, tc),
                segmentsPerPage: try tc.draw(
                    .array(of: .int(in: 1...12), count: 1...4), named: "segments per page"),
                hasOtherStream: try tc.draw(.bool(), named: "has another stream"),
                before: try tc.draw(.array(of: video, count: 0...3), named: "before"))
            #expect(MusicTags.read(file.bytes) == .success(MusicTags(values)))
            if !file.before.isEmpty { try tc.event("streams before") }
            try tc.event("\(file.codec)")
            if file.comments.count > 255 * (file.segmentsPerPage.max() ?? 1) {
                try tc.event("over pages")
                if file.hasOtherStream { try tc.event("another stream") }
            }
        }
    }
}

#endif
