import Bytes
import BytesReader
import FP

/// Reads the tags of MP4 files that contain only audio, such as the files of iTunes.
enum M4A {
    /// The names of the values in the metadata lists. The short names of iTunes come first.
    static let names = TagNames(
        title: ["©nam"] + long("title"), artist: ["©ART"] + long("artist"),
        album: ["©alb"] + long("album"),
        albumArtist: ["aART"] + long("album_artist", "albumartist"),
        track: ["trkn"] + long("track"), disc: ["disk"] + long("disc"),
        date: ["©day"] + long("date", "year", "creationdate"),
        genre: ["©gen", "gnre"] + long("genre"), composer: ["©wrt"] + long("composer"))
    private static let wanted = names.all

    /// Returns the long names of a value. FFmpeg writes them as they are, and programs from Apple
    /// write them with a prefix.
    private static func long(_ names: String...) -> [String] {
        names.flatMap { [$0, "com.apple.quicktime.\($0)"] }
    }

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
