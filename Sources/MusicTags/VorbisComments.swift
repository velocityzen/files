import Bytes
import BytesReader
import FP

/// Reads Vorbis comments, the tags of FLAC, Ogg Vorbis and Opus files.
///
/// Each comment is a text such as `ARTIST=Name`. `FilesKit` has a parser of its own, which keeps
/// all comments to write them again.
enum VorbisComments {
    /// The names of the comments. Programs use different names for the same value.
    static let names = TagNames(
        title: ["TITLE"], artist: ["ARTIST"], album: ["ALBUM"],
        albumArtist: ["ALBUMARTIST", "ALBUM ARTIST", "ALBUM_ARTIST"],
        track: ["TRACKNUMBER", "TRACK", "TRACKNUM"], trackTotal: ["TRACKTOTAL", "TOTALTRACKS"],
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
    static func tags(in block: ByteSection) -> Result<MusicTags, ByteReaderError> {
        block.integer(UInt32.self, at: 0, order: .littleEndian).map(Int.init)
            .bind { program in block.integer(UInt32.self, at: 4 + program, order: .littleEndian) }
            .flatMap { program, count in
                texts(in: block, from: 8 + program, count: Int(count))
            }
            .map { MusicTags($0, names) }
    }

    /// Reads the wanted comments in a list.
    private static func texts(in block: ByteSection, from start: Int, count: Int) -> Result<
        [TagText], ByteReaderError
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
        (TagText?, next: Int), ByteReaderError
    > {
        block.decode(at: offset, upTo: 4 + startLength) { CommentStart($0) }
            .flatMap { .fromOptional($0, error: .damaged) }
            .bind { start in block.section(at: offset + 4, count: start.length) }
            .bind { start, comment in text(of: comment, start) }
            .map { _, comment, text in (text, offset + 4 + comment.size) }
    }

    /// Reads the text of a comment, or `nil` if the comment is not wanted.
    private static func text(of comment: ByteSection, _ start: CommentStart) -> Result<
        TagText?, ByteReaderError
    > {
        guard let name = start.name else {
            return .success(nil)
        }
        return comment.section(from: start.valueOffset).flatMap { value in
            value.decode { TagText(name: name, text: $0.text(encoding: .utf8)) }
        }
    }

    /// The length of a comment and its name.
    private struct CommentStart {
        /// The length of the comment, in bytes.
        let length: Int
        /// The name in uppercase, or `nil` if the comment is not wanted.
        let name: String?
        /// The offset of the text, from the start of the comment.
        let valueOffset: Int

        /// Decodes the start of a comment. The result is `nil` if a part of the length is missing.
        init?(_ bytes: RawSpan) {
            guard let length = bytes.integer(UInt32.self, at: 0, order: .littleEndian) else {
                return nil
            }
            let comment = bytes.extracting(droppingFirst: 4).extracting(first: Int(length))
            let equals = comment.offset(of: UInt8(ascii: "="))
            self.length = Int(length)
            self.name =
                equals.flatMap { comment.text(at: 0, count: $0, encoding: .utf8)?.uppercased() }
                .flatMap { wanted.contains($0) ? $0 : nil }
            self.valueOffset = equals.map { $0 + 1 } ?? 0
        }
    }
}
