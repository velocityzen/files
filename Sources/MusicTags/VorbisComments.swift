import BytesReader
import FP
import Foundation

/// Reads Vorbis comments, the tags of FLAC, Ogg Vorbis and Opus files.
///
/// Each comment is a text such as `ARTIST=Name`. `FilesKit` has a parser of its own, which keeps
/// all comments to write them again.
enum VorbisComments {
    /// The names of the comments. Programs use different names for the same value.
    static let names = TagNames(
        title: ["TITLE"], artist: ["ARTIST"], album: ["ALBUM"],
        albumArtist: ["ALBUMARTIST", "ALBUM ARTIST", "ALBUM_ARTIST"],
        track: ["TRACKNUMBER", "TRACK"], trackTotal: ["TRACKTOTAL", "TOTALTRACKS"],
        disc: ["DISCNUMBER", "DISC"], discTotal: ["DISCTOTAL", "TOTALDISCS"],
        date: ["DATE", "YEAR"],
        genre: ["GENRE"], composer: ["COMPOSER"])
    private static let wanted = names.all

    /// The number of bytes to read from the start of a comment. This is enough for its name, and
    /// usually for the whole comment.
    private static let startLength = 256

    /// Reads the tags in a block of comments.
    ///
    /// The block contains the name of the program that wrote the file, the number of comments, and
    /// the comments.
    static func tags(in block: ByteSection) -> Result<MusicTags, MediaTagsError> {
        block.integer(UInt32.self, at: 0, .little).map(Int.init)
            .bind { program in block.integer(UInt32.self, at: 4 + program, .little) }
            .flatMap { program, count in
                texts(in: block, from: 8 + program, count: Int(count))
            }
            .map { MusicTags($0, names) }
    }

    /// Reads the wanted comments in a list.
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

    /// Reads the comment at `offset`.
    ///
    /// This reads only the start of a comment that is not wanted, such as a cover picture that is
    /// stored as text.
    ///
    /// - Returns: The text, or `nil` if the comment is not wanted, with the offset of the next one.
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

    /// Reads the text of a comment, or `nil` if the comment is not wanted.
    ///
    /// - Parameters:
    ///   - comment: The whole comment.
    ///   - start: The first bytes of the comment, which are already read.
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
