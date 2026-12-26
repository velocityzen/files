import FP
import Foundation
import MediaBytes

/// A FLAC file has blocks before its sound, and one of them has the tags
enum FLAC {
    static let marker = Data("fLaC".utf8)

    private struct Block {
        let isLast: Bool
        let isComments: Bool
        let content: ByteSection
    }

    /// The tags of a file from its marker on. The blocks are gone through by their headers, so
    /// a cover is not read.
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

    /// The tags of one block with its header, as Ogg stores it
    static func tags(inBlock bytes: ByteSection) -> Result<MusicTags, MediaTagsError> {
        block(in: bytes, at: 0)
            .map { $0.isComments ? $0 : nil }
            .flatMap(tags)
    }

    private static func tags(of comments: Block?) -> Result<MusicTags, MediaTagsError> {
        comments.map { VorbisComments.tags(in: $0.content) } ?? .success(MusicTags())
    }

    /// The first bit of the header says if the block is the last, the rest of that byte is the
    /// type, and the length follows in three bytes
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
