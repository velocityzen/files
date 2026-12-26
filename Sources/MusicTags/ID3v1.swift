import Foundation
import MediaBytes

/// The oldest tag of MP3 files: 128 bytes at the end, with fields of a fixed size
enum ID3v1 {
    static let size = 128

    /// Empty tags if the file has no such tag
    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        isPresent(in: file).flatMap { isPresent in
            isPresent
                ? file.read(at: file.size - size, count: size).map(tags) : .success(MusicTags())
        }
    }

    /// An APE tag starts with `APETAGEX`, and one of the right length has the letters of this
    /// tag in the same place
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

    private static func tags(_ bytes: Data) -> MusicTags {
        let text = { (offset: Int, count: Int) in
            bytes.bytes(at: offset, count: count).flatMap { $0.text(.latin1) }
        }
        // The last two bytes of the comment are a zero and the track, if there is one
        let track = bytes.integer(UInt16.self, at: 125, .big).flatMap {
            (1...255).contains($0) ? Int($0) : nil
        }
        return MusicTags(
            title: text(3, 30), artist: text(33, 30), album: text(63, 30), track: track,
            year: text(93, 4).flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil },
            genre: bytes.last.flatMap { ID3Genre.name(at: Int($0)) })
    }
}
