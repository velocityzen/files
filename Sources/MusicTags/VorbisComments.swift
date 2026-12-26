import FP
import Foundation
import MediaBytes

/// The comments of FLAC, Ogg Vorbis and Opus: lines such as `ARTIST=Name`
enum VorbisComments {
    static let names = TagNames(
        title: ["TITLE"], artist: ["ARTIST"], album: ["ALBUM"],
        albumArtist: ["ALBUMARTIST", "ALBUM ARTIST", "ALBUM_ARTIST"],
        track: ["TRACKNUMBER", "TRACK"], trackTotal: ["TRACKTOTAL", "TOTALTRACKS"],
        disc: ["DISCNUMBER", "DISC"], discTotal: ["DISCTOTAL", "TOTALDISCS"],
        date: ["DATE", "YEAR"],
        genre: ["GENRE"], composer: ["COMPOSER"])
    private static let wanted = names.all

    /// Enough of a comment to know its name, and most often all of it
    private static let startLength = 256

    /// The block has the name of the program that wrote the file, the count of comments, and
    /// the comments
    static func tags(in block: ByteSection) -> Result<MusicTags, MediaTagsError> {
        block.integer(UInt32.self, at: 0, .little).map(Int.init)
            .bind { program in block.integer(UInt32.self, at: 4 + program, .little) }
            .flatMap { program, count in
                texts(in: block, from: 8 + program, count: Int(count))
            }
            .map { MusicTags($0, names) }
    }

    private static func texts(in block: ByteSection, from start: Int, count: Int) -> Result<
        [TagText], MediaTagsError
    > {
        unfold(from: (offset: start, left: count)) { offset, left in
            left == 0
                ? .success(nil)
                : comment(in: block, at: offset).map { text, next in (text, (next, left - 1)) }
        }
        .map { $0.compact() }
    }

    /// The comment at `offset`, if it is one of the wanted, and where the next one starts. Of
    /// any other, such as a cover written as text, only the start is read.
    private static func comment(in block: ByteSection, at offset: Int) -> Result<
        (TagText?, next: Int), MediaTagsError
    > {
        block.read(at: offset, upTo: 4 + startLength)
            .bind { start in
                .fromOptional(start.integer(UInt32.self, at: 0, .little), error: .damaged)
            }
            .bind { _, length in block.section(at: offset + 4, count: Int(length)) }
            .bind { start, _, comment in
                text(of: comment, start: start.dropFirst(4).prefix(comment.size))
            }
            .map { _, _, comment, text in (text, offset + 4 + comment.size) }
    }

    private static func text(of comment: ByteSection, start: Data) -> Result<
        TagText?, MediaTagsError
    > {
        guard let equals = start.firstIndex(of: UInt8(ascii: "=")),
            let name = start[..<equals].text(.utf8)?.uppercased(), wanted.contains(name)
        else {
            return .success(nil)
        }
        let value = equals - start.startIndex + 1
        return (comment.size > start.count ? comment.readAll() : .success(start))
            .map { TagText(name: name, text: $0.dropFirst(value).text(.utf8)) }
    }
}
