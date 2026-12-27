import BytesReader
import FP
import Foundation

/// Reads the ID3v2 tag, which MP3 files have at the start, and WAV and AIFF files in a chunk.
///
/// The tag is a list of frames, and each frame has a name and one value. Three versions of the tag
/// are in use: 2.2, 2.3 and 2.4. Each version stores the sizes of its frames differently.
enum ID3v2 {
    /// The first three bytes of each tag.
    static let marker = Data("ID3".utf8)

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
    static func read(_ section: ByteSection) -> Result<Tag, MediaTagsError> {
        section.read(at: 0, count: ID3v2Header.length)
            .flatMap { .fromOptional(ID3v2Header($0), error: .damaged) }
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
        [TagText], MediaTagsError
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

    /// Undoes the unsynchronization of a whole tag, if necessary. See `Data.synchronized`.
    ///
    /// Before version 2.4, the sizes of the frames do not include the added zeros. The zeros must
    /// therefore be removed before the frames are read, and this loads the whole tag.
    private static func synchronized(_ content: ByteSection, _ header: ID3v2Header) -> Result<
        ByteSection, MediaTagsError
    > {
        header.isUnsynchronized && header.layout != .v24
            ? content.readAll().map { ByteSection(ByteReader($0.synchronized)) }
            : .success(content)
    }

    /// Returns the content without the optional second header at its start.
    private static func withoutExtendedHeader(
        _ content: ByteSection, _ header: ID3v2Header
    ) -> Result<ByteSection, MediaTagsError> {
        guard header.hasExtendedHeader else {
            return .success(content)
        }
        return content.integer(UInt32.self, at: 0, .big)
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
    /// `Data.synchronized`.
    let isUnsynchronized: Bool
    /// A Boolean value that indicates whether a second header comes before the frames.
    let hasExtendedHeader: Bool
    /// The size of the tag without its header and its footer, in bytes.
    let contentSize: Int
    /// The size of the whole tag, in bytes.
    let tagSize: Int

    /// Decodes a header. The result is `nil` if the bytes are not a valid header.
    init?(_ bytes: Data) {
        guard bytes.starts(with: ID3v2.marker),
            let version = bytes.integer(UInt8.self, at: 3, .big),
            let flags = bytes.integer(UInt8.self, at: 5, .big),
            let size = bytes.integer(UInt32.self, at: 6, .big).flatMap(\.synchsafe)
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

extension Data {
    /// The bytes without the zero after each byte with the value 255.
    ///
    /// Old players can mistake a byte of 255 in a tag for the start of audio. To prevent this, ID3
    /// adds a zero after it and calls the result unsynchronized. This property removes the zeros.
    var synchronized: Data {
        withUnsafeBytes { bytes in
            Data(
                [UInt8](unsafeUninitializedCapacity: bytes.count) { buffer, count in
                    let target = UnsafeMutableRawBufferPointer(buffer)
                    var start = 0
                    while start < bytes.count {
                        let end = bytes.offset(of: 255, from: start).map { $0 + 1 } ?? bytes.count
                        UnsafeMutableRawBufferPointer(rebasing: target[count...])
                            .copyMemory(from: UnsafeRawBufferPointer(rebasing: bytes[start..<end]))
                        count += end - start
                        // If there is a byte after `end`, the byte before `end` is 255
                        start = end < bytes.count && bytes[end] == 0 ? end + 1 : end
                    }
                })
        }
    }
}
