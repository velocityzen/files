import FP
import Foundation
import MediaBytes

/// The tags of a WAV file without ID3: a list of small chunks, one for each value
enum RIFFInfo {
    static let names = TagNames(
        title: ["INAM"], artist: ["IART"], album: ["IPRD"], albumArtist: [],
        track: ["ITRK", "IPRT"], disc: [], date: ["ICRD"], genre: ["IGNR"], composer: ["IMUS"])
    private static let wanted = names.all

    static func tags(in chunks: [Chunk]) -> Result<MusicTags, MediaTagsError> {
        chunks.list("INFO")
            .map { $0 ?? [] }
            .flatMap { values in
                wanted.sorted().traverse { name in
                    values.text(of: name).map { TagText(name: name, text: $0) }
                }
            }
            .map { MusicTags($0.compact(), names) }
    }
}
