import FP
import Foundation
import MediaBytes

/// The tags of a WAV file without ID3: a list of small chunks, one for each value
enum RIFFInfo {
    static let names = TagNames(
        title: ["INAM"], artist: ["IART"], album: ["IPRD"], albumArtist: [],
        track: ["ITRK", "IPRT"], disc: [], date: ["ICRD"], genre: ["IGNR"], composer: ["IMUS"])
    private static let wanted = names.all

    /// The tags in the first of the lists that holds any
    static func tags(in chunks: [Chunk]) -> Result<MusicTags, MediaTagsError> {
        chunks.filter { $0.name == "LIST" }
            .firstValue { list in
                list.content.read(at: 0, upTo: 4).map { $0.name(at: 0) == "INFO" ? list : nil }
            }
            .mapFound { list in list.content.chunks(.riff, from: 4) }
            .map { values in (values ?? []).filter { wanted.contains($0.name) } }
            .flatMap { values in values.traverse(text) }
            .map { MusicTags($0.compact(), names) }
    }

    /// The format says nothing about the encoding. Text that is valid as UTF-8 almost never is
    /// anything else.
    private static func text(of chunk: Chunk) -> Result<TagText?, MediaTagsError> {
        chunk.content.readAll().map { bytes in
            TagText(name: chunk.name, text: bytes.text(.utf8) ?? bytes.text(.latin1))
        }
    }
}
