import FP
import Foundation

/// A named part of a file.
///
/// Many media formats are a sequence of such parts. MP4 calls them boxes, QuickTime calls them
/// atoms, and RIFF and PNG call them chunks.
package struct Chunk {
    /// The four characters that name the chunk, such as `moov`.
    package let name: String
    /// The bytes of the chunk, without its header.
    package let content: ByteSection
}

/// The way in which a format writes the header of each chunk.
package enum ChunkLayout: Sendable {
    /// The layout of MP4, MOV and HEIC files.
    ///
    /// The length comes first, then the name. The length includes the header.
    case iso
    /// The layout of WAV, AVI and WebP files.
    ///
    /// The name comes first, then the length. If the length is odd, one more byte follows the
    /// content. If a recording was interrupted, the length of the last chunk can be too large.
    case riff
    /// The layout of AIFF files. It is the same as ``riff``, but the length is big-endian.
    case iff
    /// The layout of PNG files.
    ///
    /// The length comes first, then the name. A checksum of four bytes follows the content.
    case png
}

extension ByteSection {
    /// Lists the chunks that follow one another in this section.
    ///
    /// This reads only the headers of the chunks, so a large chunk costs no more than a small one.
    ///
    /// - Parameters:
    ///   - layout: The way in which the format writes the header of a chunk.
    ///   - offset: The offset of the first chunk.
    ///   - isLast: Returns `true` for the last chunk to list. The default lists all chunks.
    /// - Returns: The chunks in file order, or ``MediaTagsError/damaged`` if a length is not valid.
    package func chunks(
        _ layout: ChunkLayout, from offset: Int = 0,
        until isLast: (Chunk) -> Bool = { _ in false }
    ) -> Result<[Chunk], MediaTagsError> {
        unfold(from: offset, until: isLast) { offset in
            // A rest that is too short for a header is padding, or the zeros that end a
            // QuickTime list
            size - offset >= 8 ? chunk(layout, at: offset).map(Optional.some) : .success(nil)
        }
    }

    /// Finds the first chunk with a name.
    ///
    /// - Parameters:
    ///   - name: The four characters that name the chunk.
    ///   - layout: The way in which the format writes the header of a chunk.
    ///   - offset: The offset of the first chunk to look at.
    /// - Returns: The content of the chunk, or `nil` if no chunk has the name.
    package func chunk(_ name: String, _ layout: ChunkLayout, from offset: Int = 0) -> Result<
        ByteSection?, MediaTagsError
    > {
        chunks(layout, from: offset) { $0.name == name }
            .map { $0.last { $0.name == name }?.content }
    }

    /// Returns the part of a RIFF or IFF file that contains its chunks.
    ///
    /// It starts after the first header and the four letters that name the format. The length in
    /// that header is ignored, because it is often wrong. Some cameras write a wrong length, and a
    /// program that is interrupted cannot write the correct one.
    package func form() -> Result<ByteSection, MediaTagsError> {
        section(from: 12)
    }

    /// Reads the header of the chunk at `offset`.
    ///
    /// - Returns: The chunk and the offset of the next one, which is always larger than `offset`.
    private func chunk(_ layout: ChunkLayout, at offset: Int) -> Result<
        (value: Chunk, next: Int), MediaTagsError
    > {
        read(at: offset, upTo: 16)
            .map { header in ChunkExtent(header, layout, available: size - offset) }
            .flatMap { .fromOptional($0, error: .damaged) }
            .bind { extent in section(at: offset + extent.header, count: extent.content) }
            .map { extent, content in
                // A file can end without the last padding byte or checksum
                let end = offset + extent.header + extent.content + extent.trailer
                return (Chunk(name: extent.name, content: content), end)
            }
    }
}

/// The name of a chunk and the sizes of its parts, in bytes.
private struct ChunkExtent {
    let name: String
    /// The size of the header.
    let header: Int
    /// The size of the content.
    let content: Int
    /// The size of the padding or the checksum after the content.
    let trailer: Int

    /// Decodes the header of a chunk.
    ///
    /// The result is `nil` if the length is not valid, or if it is more than the number of bytes
    /// that are `available`.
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
                // Zero means that the box continues to the end
                case 0: content = available - header
                // One means that a length of 64 bits follows the name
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
    /// Returns the four characters at `offset`, or `nil` if there are fewer than four bytes.
    ///
    /// Each byte is one Latin-1 character, because some names start with `©`.
    package func name(at offset: Int) -> String? {
        bytes(at: offset, count: 4).map { bytes in
            String(String.UnicodeScalarView(bytes.map(Unicode.Scalar.init)))
        }
    }
}
