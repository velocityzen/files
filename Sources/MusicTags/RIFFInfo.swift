import Bytes
import BytesReader
import FP

/// Reads the `INFO` list of a WAV file, which is a list of small chunks with one value each.
enum RIFFInfo {
    /// The names of the chunks. The list has no album artist and no disc.
    static let names = TagNames(
        title: ["INAM"], artist: ["IART"], album: ["IPRD"], albumArtist: [],
        track: ["ITRK", "IPRT"], disc: [], date: ["ICRD"], genre: ["IGNR"], composer: ["IMUS"])
    private static let wanted = names.all.sorted().compactMap(ChunkName.init)

    /// Reads the tags in the chunks of a file. Each tag is `nil` if the file has no `INFO` list.
    static func tags(in chunks: [Chunk]) -> Result<MusicTags, ByteReaderError> {
        chunks.list(ofType: "INFO")
            .map { $0 ?? [] }
            .flatMap { values in
                wanted.traverse { name in
                    values.text(of: name) { $0.latin1OrWindowsText }
                        .map { TagText(name: name.text, text: $0) }
                }
            }
            .map { MusicTags($0.compact(), names) }
    }
}
