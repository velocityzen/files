import FP
import Foundation
import MediaBytes

/// The tags of MP4 files with sound only, such as the ones from iTunes
enum M4A {
    static let names = TagNames(
        title: ["©nam"], artist: ["©ART"], album: ["©alb"], albumArtist: ["aART"],
        track: ["trkn"], disc: ["disk"], date: ["©day"], genre: ["©gen", "gnre"],
        composer: ["©wrt"])

    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        Movie.box(in: file)
            .mapFound { movie in Movie.items(in: movie, named: names.all) }
            .map { values in MusicTags((values ?? []).compactMap(text), names) }
    }

    /// Most values are texts, and some are numbers of two bytes
    private static func text(_ value: MovieValue) -> TagText? {
        let number = { (offset: Int) in
            value.bytes.integer(UInt16.self, at: offset, .big).map(Int.init)
        }
        let text: String? =
            switch value.name {
                // After two bytes that are not used. The count of tracks or discs follows.
                case "trkn", "disk": number(2).map { "\($0)/\(number(4) ?? 0)" }
                // The numbers of ID3v1, which start at zero, plus one
                case "gnre": number(0).flatMap { ID3Genre.name(at: $0 - 1) }
                default: value.text
            }
        return TagText(name: value.name, text: text)
    }
}
