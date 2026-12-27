import BytesReader
import FP
import Foundation

/// Reads the tags of FLAC files.
///
/// A FLAC file has a list of metadata blocks before the audio. One of the blocks contains the tags.
enum FLAC {
    /// The first four bytes of each FLAC file.
    static let marker = Data("fLaC".utf8)

    /// One metadata block.
    private struct Block {
        /// A Boolean value that indicates whether the audio follows this block.
        let isLast: Bool
        let isComments: Bool
        let content: ByteSection
    }

    /// Reads the tags of a file. Each tag is `nil` if no block contains tags.
    ///
    /// This reads only the headers of the other blocks, so it does not load a cover picture.
    ///
    /// - Parameter file: The file, from its marker.
    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        unfold(from: Optional(marker.count), until: \.isComments) { offset in
            Result.success(offset).mapFound { offset in
                block(in: file, at: offset).map { block in
                    (block, block.isLast ? nil : offset + 4 + block.content.size)
                }
            }
        }
        .map { blocks in blocks.last(where: \.isComments) }
        .flatMap(tags)
    }

    /// Reads the tags in a single block with its header. Ogg files store FLAC tags in this way.
    static func tags(inBlock bytes: ByteSection) -> Result<MusicTags, MediaTagsError> {
        block(in: bytes, at: 0)
            .map { $0.isComments ? $0 : nil }
            .flatMap(tags)
    }

    /// Reads the tags in a block, or returns no tags if there is no block.
    private static func tags(of comments: Block?) -> Result<MusicTags, MediaTagsError> {
        comments.map { VorbisComments.tags(in: $0.content) } ?? .success(MusicTags())
    }

    /// Reads the header of the block at `offset`.
    ///
    /// The header has four bytes. The first bit says whether this is the last block, the next seven
    /// bits are the type, and the other three bytes are the length.
    private static func block(in file: ByteSection, at offset: Int) -> Result<
        Block, MediaTagsError
    > {
        file.integer(UInt32.self, at: offset, .big)
            .bind { header in file.section(at: offset + 4, count: Int(header & 0xFF_FFFF)) }
            .map { header, content in
                Block(
                    isLast: header >> 31 == 1, isComments: header >> 24 & 0x7F == 4,
                    content: content)
            }
    }
}
