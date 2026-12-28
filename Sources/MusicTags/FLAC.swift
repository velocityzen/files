import Bytes
import BytesReader
import FP

/// Reads the tags of FLAC files.
///
/// A FLAC file has a list of metadata blocks before the audio. One of the blocks contains the tags.
enum FLAC {
    /// The length of the marker at the start of a FLAC file, in bytes.
    private static let markerLength = 4
    /// The type of the block that contains the tags.
    private static let comments = ChunkName(code: 4)

    /// Reads the tags of a file. Each tag is `nil` if no block contains tags.
    ///
    /// This reads only the headers of the other blocks, so it does not load a cover picture.
    ///
    /// - Parameter file: The file, from its marker.
    static func tags(in file: ByteSection) -> Result<MusicTags, ByteReaderError> {
        tags(inBlocks: file, from: markerLength)
    }

    /// Reads the tags in metadata blocks.
    ///
    /// - Parameters:
    ///   - blocks: The section that contains the blocks. Ogg files store one block in a packet.
    ///   - offset: The offset of the first block.
    static func tags(
        inBlocks blocks: ByteSection, from offset: Int = 0
    ) -> Result<MusicTags, ByteReaderError> {
        blocks.chunk(named: comments, layout: .flac, from: offset)
            .mapFound(VorbisComments.tags(in:))
            .map { $0 ?? MusicTags() }
    }
}
