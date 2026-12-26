import Foundation
import MediaBytes

/// The oldest tag of MP3 files: 128 bytes at the end, with fields of a fixed size
enum ID3v1 {
    static let size = 128

    /// Empty tags if the file has no such tag
    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        guard file.size >= size else {
            return .success(MusicTags())
        }
        return file.read(at: file.size - size, count: size).map { bytes in
            guard bytes.starts(with: Data("TAG".utf8)) else {
                return MusicTags()
            }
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
}
