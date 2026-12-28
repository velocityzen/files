// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Bytes
import BytesReader
import Foundation
import HegelTesting
import MediaFuzzing
import MediaSamples
import Testing

@testable import MusicTags

extension MusicTags {
    /// The tags of a file in memory
    static func read(
        _ file: [UInt8], limit: Int = ByteReader.defaultLimit
    ) -> Result<MusicTags, MediaTagsError> {
        readTags(in: Data(file), formats: formats, limit: limit)
    }
}

@Suite("Music tags properties", .hegel)
struct MusicTagsProperties {
    /// A cover before the title costs nothing, whatever its size: the limit is less than the
    /// smallest. Each size is tried in every format.
    @Test(.hegel(testCases: 20))
    func coversAreNotRead() throws {
        try property { tc in
            let size = try tc.draw(.int(in: 100_000...3_000_000), named: "size")
            let cover = [UInt8](repeating: 65, count: size)
            let title = VorbisBlock(comments: ["TITLE=a"]).bytes
            let tag = ID3Tag(
                version: 4,
                frames: [
                    .init(name: "APIC", content: cover), .init(name: "TIT2", content: [3, 97]),
                ]
            ).bytes
            for format in ["ID3", "FLAC", "Ogg", "M4A", "APE", "WAV", "AIFF", "WMA"] {
                let file =
                    switch format {
                        case "ID3": tag + sound
                        case "WAV": ChunkFile.riff("WAVE", [("data", cover), ("id3 ", tag)])
                        case "AIFF": ChunkFile.aiff([("SSND", cover), ("ID3 ", tag)])
                        // A value by name has a length of two bytes, so a cover of this size is
                        // in an object of its own
                        case "WMA":
                            ASFFile(
                                title: "a", artist: "", values: [], isDescriptionFirst: false,
                                other: cover
                            ).bytes
                        case "FLAC": FLACFile(blocks: [(6, cover), (4, title)]).bytes
                        case "M4A":
                            MovieFile().bytes(
                                brand: "M4A ",
                                MovieFile().userData(items: [
                                    MovieFile.item("covr", type: 13, cover),
                                    MovieFile.item("©nam", [97]),
                                ]))
                        case "APE":
                            Array("MAC ".utf8) + little(3_990, 2)
                                + APETag(items: [
                                    .init(name: "Cover Art (Front)", flags: 0b010, value: cover),
                                    .init(name: "Title", value: [97]),
                                ]).bytes
                        default:
                            OggFile(
                                codec: .opus,
                                comments: VorbisBlock(
                                    comments: [
                                        "METADATA_BLOCK_PICTURE="
                                            + String(decoding: cover, as: UTF8.self),
                                        "TITLE=a",
                                    ]
                                ).bytes, segmentsPerPage: [255]
                            ).bytes
                    }
                #expect(
                    MusicTags.read(file, limit: 60_000) == .success(MusicTags(title: "a")),
                    "\(format)")
            }
        }
    }

    static let samples = Result { try MediaSamples.contents(.music) }

    /// Samples with any damage give tags or a reason, and never a crash.
    @Test(.hegel(testCases: 3_000))
    func damagedSamplesEnd() throws {
        let samples = try Self.samples.get()
        try property(reaching: Fuzzing.outcomes) { tc in
            try Fuzzing.read(samples, in: MusicTags.formats, empty: MusicTags(), tc)
        }
    }
}

#endif
