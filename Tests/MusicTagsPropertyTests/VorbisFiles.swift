// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import MediaFuzzing

/// A block of Vorbis comments
struct VorbisBlock: Sendable {
    var program = "test"
    var comments: [String]

    var bytes: [UInt8] {
        let text = { (text: String) in little(text.utf8.count, 4) + Array(text.utf8) }
        return text(program) + little(comments.count, 4) + comments.flatMap(text)
    }
}

struct FLACFile: Sendable {
    var blocks: [(type: UInt8, content: [UInt8])]

    var bytes: [UInt8] {
        let all = [(type: UInt8(0), content: [UInt8](repeating: 1, count: 34))] + blocks
        let written = all.enumerated().flatMap { index, block in
            [(index == all.count - 1 ? 0x80 : 0) | block.type] + big(block.content.count, 3)
                + block.content
        }
        return Array("fLaC".utf8) + written + [0xFF, 0xF8, 1, 2]
    }
}

/// An Ogg file with comments in its second packet
struct OggFile: Sendable {
    enum Codec: CaseIterable, Sendable {
        case vorbis, opus, flac
    }

    var codec: Codec
    var comments: [UInt8]
    /// How many segments each page takes after the first page, over and over
    var segmentsPerPage: [Int]
    /// Whether a page of another stream follows each page
    var hasOtherStream = false
    /// The first packets of streams that come before the one with audio
    var before: [[UInt8]] = []

    private var packets: [[UInt8]] {
        switch codec {
            case .vorbis:
                [
                    [1] + Array("vorbis".utf8) + [UInt8](repeating: 0, count: 23),
                    [3] + Array("vorbis".utf8) + comments + [1], [5, 5, 5],
                ]
            case .opus:
                [
                    Array("OpusHead".utf8) + [UInt8](repeating: 1, count: 11),
                    Array("OpusTags".utf8) + comments, [7],
                ]
            case .flac:
                [
                    [0x7F] + Array("FLAC".utf8) + [1, 0, 0, 1] + Array("fLaC".utf8)
                        + [UInt8](repeating: 0, count: 38),
                    [0x84] + big(comments.count, 3) + comments, [255, 248],
                ]
        }
    }

    private static func page(
        _ stream: Int, _ segments: ArraySlice<[UInt8]>, isStart: Bool = false
    ) -> [UInt8] {
        Array("OggS".utf8) + [0, isStart ? 2 : 0] + [UInt8](repeating: 0, count: 8)
            + little(stream, 4)
            + [UInt8](repeating: 0, count: 8) + [UInt8(segments.count)]
            + segments.map { UInt8($0.count) } + segments.flatMap(\.self)
    }

    var bytes: [UInt8] {
        // All streams start before one of them goes on. The first packet has a page of its own.
        var file = before.enumerated().flatMap { index, packet in
            Self.page(10 + index, [packet], isStart: true)
        }
        file += Self.page(1, packets.prefix(1), isStart: true)
        if hasOtherStream { file += Self.page(2, [[1, 2, 3]]) }
        // Each packet in segments of 255 bytes, and a shorter one that ends it
        var segments = packets.dropFirst().flatMap { packet in
            stride(from: 0, through: packet.count, by: 255).map {
                Array(packet[$0..<min($0 + 255, packet.count)])
            }
        }[...]
        var index = 0
        while !segments.isEmpty {
            let count = segmentsPerPage[index % segmentsPerPage.count]
            file += Self.page(1, segments.prefix(count))
            if hasOtherStream { file += Self.page(2, [[1, 2, 3]]) }
            segments = segments.dropFirst(count)
            index += 1
        }
        return file
    }
}

#endif
