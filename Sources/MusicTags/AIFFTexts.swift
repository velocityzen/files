import Bytes
import BytesReader
import FP

/// Reads the chunks with text of an AIFF file.
///
/// AIFF had these chunks before programs started to write ID3 tags. A file has at most a title and
/// an artist in them.
enum AIFFTexts {
    /// Reads the tags in the chunks of a file. Each tag is `nil` if the file has no such chunk.
    static func tags(in chunks: [Chunk]) -> Result<MusicTags, ByteReaderError> {
        // The format is from the time of Mac OS Roman
        let text = { (name: ChunkName) in chunks.text(of: name) { $0.text(encoding: .macOSRoman) } }
        return text("NAME")
            .bind { _ in text("AUTH") }
            .map { title, artist in MusicTags(title: title, artist: artist) }
    }
}
