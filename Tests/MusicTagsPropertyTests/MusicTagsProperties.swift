// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MediaBytes
import MediaFuzzing
import MediaSamples
import Testing

@testable import MusicTags

extension MusicTags {
    /// The tags of a file in memory
    static func read(
        _ file: [UInt8], limit: Int = ByteReader.defaultLimit
    ) -> Result<MusicTags, MediaTagsError> {
        readTags(from: ByteReader(Data(file), limit: limit), in: formats)
    }
}

@Suite("Music tags properties", .hegel)
struct MusicTagsProperties {
    /// A cover before the title costs nothing, whatever its size: the limit is less than the
    /// smallest.
    @Test(.hegel(testCases: 20))
    func coversAreNotRead() throws {
        try property(reaching: ["ID3", "FLAC", "Ogg"]) { tc in
            let size = try tc.draw(.int(in: 100_000...3_000_000), named: "size")
            let cover = [UInt8](repeating: 65, count: size)
            let title = VorbisBlock(comments: ["TITLE=a"]).bytes
            let format = try tc.draw(.element(of: ["ID3", "FLAC", "Ogg"]), named: "format")
            let file =
                switch format {
                    case "ID3":
                        ID3Tag(
                            version: 4,
                            frames: [
                                .init(name: "APIC", content: cover),
                                .init(name: "TIT2", content: [3, 97]),
                            ]
                        ).bytes + sound
                    case "FLAC": FLACFile(blocks: [(6, cover), (4, title)]).bytes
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
            #expect(MusicTags.read(file, limit: 60_000) == .success(MusicTags(title: "a")))
            try tc.event(format)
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
