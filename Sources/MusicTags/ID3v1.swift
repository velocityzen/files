import BytesReader
import Foundation

/// Reads the ID3v1 tag, the oldest tag of MP3 files.
///
/// The tag is the last 128 bytes of the file. All its fields have a fixed size.
enum ID3v1 {
    /// The size of the tag, in bytes.
    static let size = 128

    /// Reads the tags of a file. Each tag is `nil` if the file has no ID3v1 tag.
    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        isPresent(in: file).flatMap { isPresent in
            isPresent
                ? file.read(at: file.size - size, count: size).map(tags) : .success(MusicTags())
        }
    }

    /// Finds out whether a file ends with an ID3v1 tag, which starts with `TAG`.
    ///
    /// An APE tag starts with `APETAGEX`, which also contains `TAG`. If an APE tag has a specific
    /// length, these letters are at the same place, so this also looks at the bytes around them.
    private static func isPresent(in file: ByteSection) -> Result<Bool, MediaTagsError> {
        let before = min(3, file.size - size)
        guard before >= 0 else {
            return .success(false)
        }
        return file.read(at: file.size - size - before, count: before + 5).map { bytes in
            bytes.dropFirst(before).starts(with: Data("TAG".utf8))
                && bytes != Data("APETAGEX".utf8)
        }
    }

    /// Decodes the 128 bytes of a tag.
    private static func tags(_ bytes: Data) -> MusicTags {
        let text = { (offset: Int, count: Int) in
            bytes.bytes(at: offset, count: count).flatMap { $0.text(.latin1) }
        }
        // If the tag has a track number, the last two bytes of the comment are a zero and the
        // number
        let track = bytes.integer(UInt16.self, at: 125, .big).flatMap {
            (1...255).contains($0) ? Int($0) : nil
        }
        return MusicTags(
            title: text(3, 30), artist: text(33, 30), album: text(63, 30), track: track,
            year: text(93, 4).flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil },
            genre: bytes.last.flatMap { ID3Genre.name(at: Int($0)) })
    }
}
