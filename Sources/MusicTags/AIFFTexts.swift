import Bytes
import BytesReader
import FP

/// Reads the chunks with text of an AIFF file.
///
/// AIFF had these chunks before programs started to write ID3 tags. A file has at most a title and
/// an artist in them.
enum AIFFTexts {
    /// The names of the chunks that have a tag.
    private static let title: ChunkName = "NAME"
    private static let artist: ChunkName = "AUTH"

    /// Reads the tags in the chunks of a file. Each tag is `nil` if the file has no such chunk.
    static func tags(in chunks: [Chunk]) -> Result<MusicTags, ByteReaderError> {
        // The format is from the time of Mac OS Roman
        let text = { name in chunks.text(of: name) { $0.text(encoding: .macOSRoman) } }
        return text(title)
            .bind { _ in text(artist) }
            .map { title, artist in MusicTags(title: title, artist: artist) }
    }
}
