import Bytes
import BytesReader

/// Reads the ID3v1 tag, the oldest tag of MP3 files.
///
/// The tag is the last 128 bytes of the file. All its fields have a fixed size.
enum ID3v1 {
    /// The size of the tag, in bytes.
    static let size = 128
    /// The first bytes of the tag.
    private static let marker = Array("TAG".utf8)
    /// The first bytes of the header and the footer of an APE tag.
    private static let apeMarker = Array("APETAGEX".utf8)

    /// Reads the tags of a file. Each tag is `nil` if the file has no ID3v1 tag.
    static func tags(in file: ByteSection) -> Result<MusicTags, ByteReaderError> {
        isPresent(in: file).flatMap { isPresent in
            isPresent
                ? file.decode(at: file.size - size, upTo: size, tags) : .success(MusicTags())
        }
    }

    /// Finds out whether a file ends with an ID3v1 tag, which starts with `TAG`.
    ///
    /// An APE tag starts with `APETAGEX`, which also contains `TAG`. If an APE tag has a specific
    /// length, these letters are at the same place, so this also looks at the bytes around them.
    private static func isPresent(in file: ByteSection) -> Result<Bool, ByteReaderError> {
        let before = min(3, file.size - size)
        guard before >= 0 else {
            return .success(false)
        }
        return file.decode(at: file.size - size - before, upTo: before + 5) { bytes in
            bytes.extracting(droppingFirst: before).starts(with: marker)
                && !bytes.starts(with: apeMarker)
        }
    }

    /// Decodes the 128 bytes of a tag.
    private static func tags(_ bytes: RawSpan) -> MusicTags {
        // If the tag has a track number, the last two bytes of the comment are a zero and the
        // number
        let track = bytes.integer(UInt16.self, at: 125, order: .bigEndian).flatMap {
            (1...255).contains($0) ? Int($0) : nil
        }
        return MusicTags(
            title: text(in: bytes, at: 3, count: 30),
            artist: text(in: bytes, at: 33, count: 30),
            album: text(in: bytes, at: 63, count: 30), track: track,
            year: text(in: bytes, at: 93, count: 4).flatMap { Int($0) }.flatMap {
                $0 > 0 ? $0 : nil
            },
            genre: bytes.byte(at: 127).flatMap { ID3Genre.name(at: Int($0)) })
    }

    /// Decodes one field of a tag.
    private static func text(in tag: RawSpan, at offset: Int, count: Int) -> String? {
        tag.extracting(droppingFirst: offset).extracting(first: count).latin1OrWindowsText
    }
}
