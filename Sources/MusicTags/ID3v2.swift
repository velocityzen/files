import Bytes
import BytesReader
import FP

/// Reads the ID3v2 tag, which MP3 files have at the start, and WAV and AIFF files in a chunk.
///
/// The tag is a list of frames, and each frame has a name and one value. Three versions of the tag
/// are in use: 2.2, 2.3 and 2.4. Each version stores the sizes of its frames differently.
enum ID3v2 {
    /// The first three bytes of each tag.
    static let marker = Array("ID3".utf8)

    /// The names of the frames. The names of versions 2.3 and 2.4 have four letters, and the names
    /// of version 2.2 have three.
    static let names = TagNames(
        title: ["TIT2", "TT2"], artist: ["TPE1", "TP1"], album: ["TALB", "TAL"],
        albumArtist: ["TPE2", "TP2"], track: ["TRCK", "TRK"], disc: ["TPOS", "TPA"],
        date: ["TDRC", "TYER", "TYE", "TDRL"], genre: ["TCON", "TCO"], composer: ["TCOM", "TCM"])
    private static let wanted = names.all

    /// A tag and the space that it takes in the file.
    struct Tag {
        var tags = MusicTags()
        /// The size of the whole tag from its marker, in bytes.
        var size = 0
    }

    /// Reads the tag at the start of a section.
    ///
    /// This does not load frames that are not wanted, such as a cover picture.
    static func read(_ section: ByteSection) -> Result<Tag, ByteReaderError> {
        section.decode(at: 0, upTo: ID3v2Header.length) { ID3v2Header($0) }
            .flatMap { .fromOptional($0, error: .damaged) }
            .bind { header in section.section(at: ID3v2Header.length, count: header.contentSize) }
            .bind { header, content in texts(in: content, header) }
            .map { header, _, texts in
                var tags = MusicTags(texts, names)
                tags.genre = tags.genre.flatMap(ID3Genre.name(of:))
                return Tag(tags: tags, size: header.tagSize)
            }
    }

    /// Reads the texts of the wanted frames.
    private static func texts(in content: ByteSection, _ header: ID3v2Header) -> Result<
        [TagText], ByteReaderError
    > {
        guard let layout = header.layout else {
            return .success([])
        }
        return synchronized(content, header)
            .flatMap { withoutExtendedHeader($0, header) }
            .flatMap { ID3v2Frame.all(in: $0, layout) }
            .map { frames in frames.filter { wanted.contains($0.name) } }
            .flatMap { frames in frames.traverse { $0.text(header) } }
            .map { $0.compact() }
    }

    /// Undoes the unsynchronization of a whole tag, if necessary. See `RawSpan.synchronized`.
    ///
    /// Before version 2.4, the sizes of the frames do not include the added zeros. The zeros must
    /// therefore be removed before the frames are read.
    private static func synchronized(_ content: ByteSection, _ header: ID3v2Header) -> Result<
        ByteSection, ByteReaderError
    > {
        header.isUnsynchronized && header.layout != .v24
            ? content.synchronized()
            : .success(content)
    }

    /// Returns the content without the optional second header at its start.
    private static func withoutExtendedHeader(
        _ content: ByteSection, _ header: ID3v2Header
    ) -> Result<ByteSection, ByteReaderError> {
        guard header.hasExtendedHeader else {
            return .success(content)
        }
        return content.integer(UInt32.self, at: 0, order: .bigEndian)
            // In version 2.4 the size includes its own four bytes
            .map { header.layout == .v24 ? $0.synchsafe : Int($0) + 4 }
            .flatMap { .fromOptional($0, error: .damaged) }
            .flatMap { content.section(from: $0) }
    }
}

/// The first ten bytes of an ID3v2 tag.
struct ID3v2Header {
    /// The length of the header, in bytes.
    static let length = 10

    /// The layout of the frames, or `nil` if the version of the tag is not known.
    let layout: ID3v2Layout?
    /// A Boolean value that indicates whether the tag has added zeros. See
    /// `RawSpan.synchronized`.
    let isUnsynchronized: Bool
    /// A Boolean value that indicates whether a second header comes before the frames.
    let hasExtendedHeader: Bool
    /// The size of the tag without its header and its footer, in bytes.
    let contentSize: Int
    /// The size of the whole tag, in bytes.
    let tagSize: Int

    /// Decodes a header. The result is `nil` if the bytes are not a valid header.
    init?(_ bytes: RawSpan) {
        guard bytes.starts(with: ID3v2.marker),
            let version = bytes.byte(at: 3),
            let flags = bytes.byte(at: 5),
            let size = bytes.integer(UInt32.self, at: 6, order: .bigEndian).flatMap(\.synchsafe)
        else {
            return nil
        }
        let hasSecondFlag = flags & 0x40 != 0
        // In version 2.2 this flag means compression, but no compression was ever defined
        self.layout = version == 2 && hasSecondFlag ? nil : ID3v2Layout(version: version)
        self.isUnsynchronized = flags & 0x80 != 0
        self.hasExtendedHeader = version > 2 && hasSecondFlag
        self.contentSize = size
        // Version 2.4 can have a footer, which is as long as the header
        self.tagSize = Self.length + size + (version == 4 && flags & 0x10 != 0 ? Self.length : 0)
    }
}

/// The way in which a version of ID3v2 writes its frames.
enum ID3v2Layout {
    case v22, v23, v24

    /// Creates the layout of a version, such as 3 for version 2.3.
    init?(version: UInt8) {
        switch version {
            case 2: self = .v22
            case 3: self = .v23
            case 4: self = .v24
            default: return nil
        }
    }

    /// The length of the name of a frame, in bytes.
    var nameLength: Int { self == .v22 ? 3 : 4 }
    /// The length of the header of a frame, in bytes.
    var headerLength: Int { self == .v22 ? 6 : 10 }
}

extension UInt32 {
    /// The number that is stored in the lower seven bits of each byte.
    ///
    /// ID3 calls such a number synchsafe, because it never contains a byte that looks like the
    /// start of audio. The value is `nil` if the highest bit of a byte is set.
    var synchsafe: Int? {
        guard self & 0x8080_8080 == 0 else {
            return nil
        }
        return Int(
            self & 0x7F | self >> 1 & 0x3F80 | self >> 2 & 0x1F_C000 | self >> 3 & 0xFE0_0000)
    }
}
