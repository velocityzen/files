import FP
import Foundation

/// A named part of a file: a box, a chunk or an atom, as its format calls it
package struct Chunk {
    package let name: String
    package let content: ByteSection
}

/// How a format writes the name and the length before each chunk
package enum ChunkLayout: Sendable {
    /// MP4, MOV and HEIC: the length, which counts the header too, then the name
    case iso
    /// WAV, AVI and WebP: the name, then the length. An odd length has a byte after it. The
    /// last chunk of a recording that was stopped can claim more than there is.
    case riff
    /// AIFF: as RIFF, with a big-endian length
    case iff
    /// PNG: the length, then the name. A checksum of four bytes follows the content.
    case png
}

extension ByteSection {
    /// The chunks one after another from `offset`, up to the first for which `isLast` is true,
    /// or to the end. Only their headers are read, whatever they hold.
    package func chunks(
        _ layout: ChunkLayout, from offset: Int = 0,
        until isLast: (Chunk) -> Bool = { _ in false }
    ) -> Result<[Chunk], MediaTagsError> {
        unfold(from: offset, until: isLast) { offset in
            // Fewer bytes than a header takes are filling, or the zeros that end a QuickTime
            // list
            size - offset >= 8 ? chunk(layout, at: offset).map(Optional.some) : .success(nil)
        }
    }

    /// The content of the first chunk with this name, or nil if there is none
    package func chunk(_ name: String, _ layout: ChunkLayout, from offset: Int = 0) -> Result<
        ByteSection?, MediaTagsError
    > {
        chunks(layout, from: offset) { $0.name == name }
            .map { $0.last { $0.name == name }?.content }
    }

    /// The chunks of a RIFF or IFF file, after its first header and the four letters that name
    /// its format. The length in that header is not used. Some cameras write a wrong one, and
    /// a program that writes to a pipe, or that is stopped, never gets to write the right one.
    package func form() -> Result<ByteSection, MediaTagsError> {
        section(from: 12)
    }

    /// The chunk at `offset`, and where the next one starts, which is always further on
    private func chunk(_ layout: ChunkLayout, at offset: Int) -> Result<
        (value: Chunk, next: Int), MediaTagsError
    > {
        read(at: offset, upTo: 16)
            .map { header in ChunkExtent(header, layout, available: size - offset) }
            .flatMap { .fromOptional($0, error: .damaged) }
            .bind { extent in section(at: offset + extent.header, count: extent.content) }
            .map { extent, content in
                // A file can end without the last filling or checksum
                let end = offset + extent.header + extent.content + extent.trailer
                return (Chunk(name: extent.name, content: content), end)
            }
    }
}

/// What a chunk's header says, in bytes
private struct ChunkExtent {
    let name: String
    let header: Int
    let content: Int
    /// What follows the content and is not part of it
    let trailer: Int

    /// Nil for a length that can't be, or that goes past the bytes `available`
    init?(_ bytes: Data, _ layout: ChunkLayout, available: Int) {
        let isLengthFirst =
            switch layout {
                case .iso, .png: true
                case .riff, .iff: false
            }
        let order: ByteOrder =
            switch layout {
                case .riff: .little
                case .iso, .iff, .png: .big
            }
        guard let name = bytes.name(at: isLengthFirst ? 4 : 0),
            let length = bytes.integer(UInt32.self, at: isLengthFirst ? 0 : 4, order)
        else {
            return nil
        }
        self.name = name

        var header = 8
        var content = Int(length)
        if layout == .riff || layout == .iff {
            content = min(content, max(0, available - header))
        }
        if layout == .iso {
            switch length {
                // Up to the end
                case 0: content = available - header
                case 1:
                    header = 16
                    guard
                        let long = bytes.integer(UInt64.self, at: 8, .big).flatMap(
                            Int.init(exactly:)), long >= header
                    else {
                        return nil
                    }
                    content = long - header
                default: content -= header
            }
        }
        guard content >= 0, content <= available - header else {
            return nil
        }
        self.header = header
        self.content = content
        self.trailer =
            switch layout {
                case .iso: 0
                case .riff, .iff: content % 2
                case .png: 4
            }
    }
}

extension Data {
    /// A name of four characters. They are bytes, and `©` is one of them.
    package func name(at offset: Int) -> String? {
        bytes(at: offset, count: 4).map { bytes in
            String(String.UnicodeScalarView(bytes.map(Unicode.Scalar.init)))
        }
    }
}
