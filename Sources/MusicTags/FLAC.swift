import Bytes
import BytesReader
import FP

/// Reads the tags of FLAC files.
///
/// A FLAC file has a list of metadata blocks before the audio. One of the blocks contains the tags.
enum FLAC {
    /// The type of the block that contains the tags.
    private static let comments = ChunkName(code: 4)

    /// Reads the tags in the metadata blocks. Each tag is `nil` if no block contains tags.
    ///
    /// This reads only the headers of the other blocks, so it does not load a cover picture.
    ///
    /// - Parameters:
    ///   - file: The section that contains the blocks. Ogg files store one block in a packet.
    ///   - offset: The offset of the first block. A FLAC file starts with a marker of four bytes.
    static func tags(
        in file: ByteSection, from offset: Int = 4
    ) -> Result<MusicTags, ByteReaderError> {
        file.chunk(named: comments, layout: .flac, from: offset)
            .mapFound(VorbisComments.tags(in:))
            .map { $0 ?? MusicTags() }
    }
}
