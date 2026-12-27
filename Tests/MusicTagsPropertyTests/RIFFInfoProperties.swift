// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import HegelTesting
import MediaFuzzing
import Testing

@testable import MusicTags

@Suite("RIFF info properties", .hegel)
struct RIFFInfoProperties {
    private static let names: [Value.Field: String] = [
        .title: "INAM", .artist: "IART", .album: "IPRD", .track: "ITRK", .year: "ICRD",
        .genre: "IGNR", .composer: "IMUS",
    ]

    /// The list of a WAV file reads back, wherever it is and whatever other lists there are.
    @Test(.hegel(testCases: 500))
    func listReadsBack() throws {
        try property(reaching: ["Latin-1", "UTF-8", "sound without a length"]) { tc in
            let isLatin1 = try tc.draw(.bool(), named: "is Latin-1")
            let values = try tc.draw(Value.list, named: "values").filter { value in
                let isWritable =
                    !isLatin1 || value.written.unicodeScalars.allSatisfy { $0.value < 256 }
                return Self.names[value.field] != nil && isWritable
            }
            let info = values.flatMap { value in
                ChunkFile.chunk(
                    Self.names[value.field] ?? "",
                    (isLatin1
                        ? value.written.unicodeScalars.map { UInt8($0.value) }
                        : Array(value.written.utf8)) + [0])
            }
            let chunks = [
                ("fmt ", [1]), ("LIST", Array("adtl".utf8) + ChunkFile.chunk("labl", [1, 2, 3])),
                ("LIST", Array("INFO".utf8) + info), ("data", [1]),
            ]
            let isLast = try tc.draw(.bool(), named: "is last")
            let file = ChunkFile.riff("WAVE", isLast ? chunks.reversed() : chunks)
            #expect(MusicTags.read(file) == .success(MusicTags(values)))

            // A recording that was stopped, with silence or quiet sound after a length of zero.
            // The sound costs nothing.
            let sample = Gen<[UInt8]>.element(of: [[0, 0], [1, 0], [2, 0], [0xFF, 0xFF]])
            let samples = try tc.draw(.array(of: sample, count: 1...4), named: "samples")
            let sound = [[[UInt8]]](repeating: samples, count: 5_000).flatMap(\.self)
            let stopped = ChunkFile.riff("WAVE", chunks.dropLast() + [("data", [])])
            #expect(
                MusicTags.read(stopped + sound.flatMap(\.self), limit: 10_000)
                    == .success(MusicTags(values)))
            try tc.event("sound without a length")
            try tc.event(isLatin1 ? "Latin-1" : "UTF-8")
        }
    }
}

#endif
