import Bytes
import BytesReader
import FP

/// Reads the tags of MP4 files that contain only audio, such as the files of iTunes.
enum M4A {
    /// The names of the values in the metadata list.
    static let names = TagNames(
        title: ["©nam"], artist: ["©ART"], album: ["©alb"], albumArtist: ["aART"],
        track: ["trkn"], disc: ["disk"], date: ["©day"], genre: ["©gen", "gnre"],
        composer: ["©wrt"])
    private static let wanted = names.all

    /// Reads the tags of a file. Each tag is `nil` if nothing describes the file.
    static func tags(in file: ByteSection) -> Result<MusicTags, ByteReaderError> {
        Movie.box(in: file)
            .mapFound { movie in Movie.items(in: movie, named: wanted) }
            .map { values in MusicTags((values ?? []).compactMap(text), names) }
    }

    /// Converts a value to text. Most values are text, and some are numbers of two bytes.
    private static func text(_ value: MovieValue) -> TagText? {
        let number = { (offset: Int) in
            value.bytes.span.bytes.integer(UInt16.self, at: offset, order: .bigEndian).map(Int.init)
        }
        let text: String? =
            switch value.name {
                // Two bytes that are not used, the number, and the total number of tracks or discs
                case "trkn", "disk": number(2).map { "\($0)/\(number(4) ?? 0)" }
                // The number of an ID3v1 genre plus one
                case "gnre": number(0).flatMap { ID3Genre.name(at: $0 - 1) }
                default: value.text
            }
        return TagText(name: value.name, text: text)
    }
}
