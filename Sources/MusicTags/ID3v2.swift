import FP
import Foundation
import MediaBytes

/// The tag at the start of an MP3 file, and in a chunk of WAV and AIFF: frames, each with the
/// name of what it holds. Three versions are in use, and each writes sizes in its own way.
enum ID3v2 {
    static let marker = Data("ID3".utf8)

    /// The names of versions 2.3 and 2.4, and then those of 2.2
    static let names = TagNames(
        title: ["TIT2", "TT2"], artist: ["TPE1", "TP1"], album: ["TALB", "TAL"],
        albumArtist: ["TPE2", "TP2"], track: ["TRCK", "TRK"], disc: ["TPOS", "TPA"],
        date: ["TDRC", "TYER", "TYE", "TDRL"], genre: ["TCON", "TCO"], composer: ["TCOM", "TCM"])
    private static let wanted = names.all

    struct Tag {
        var tags = MusicTags()
        /// In bytes, from the marker to the end
        var size = 0
    }

    /// The tag that starts the section. Frames that hold none of the values are not read,
    /// whatever their size.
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

    private static func texts(in content: ByteSection, _ header: ID3v2Header) -> Result<
        [TagText], MediaTagsError
    > {
        guard let layout = header.layout else {
            return .success([])
        }
        return synchronised(content, header)
            .flatMap { withoutExtendedHeader($0, header) }
            .flatMap { ID3v2Frame.all(in: $0, layout) }
            .map { frames in frames.filter { wanted.contains($0.name) } }
            .flatMap { frames in frames.traverse { $0.text(header) } }
            .map { $0.compact() }
    }

    /// Before version 2.4 the sizes count the bytes as they were before zeros were put between
    /// them, so the zeros go first, and that takes reading everything
    private static func synchronised(_ content: ByteSection, _ header: ID3v2Header) -> Result<
        ByteSection, MediaTagsError
    > {
        header.isUnsynchronised && header.layout != .v24
            ? content.readAll().map { ByteSection(ByteReader($0.synchronised)) }
            : .success(content)
    }

    private static func withoutExtendedHeader(
        _ content: ByteSection, _ header: ID3v2Header
    ) -> Result<ByteSection, MediaTagsError> {
        guard header.hasExtendedHeader else {
            return .success(content)
        }
        return content.integer(UInt32.self, at: 0, .big)
            // Version 2.4 counts these four bytes too
            .map { header.layout == .v24 ? $0.synchsafe : Int($0) + 4 }
            .flatMap { .fromOptional($0, error: .damaged) }
            .flatMap { content.section(from: $0) }
    }
}

/// The ten bytes that start a tag
struct ID3v2Header {
    static let length = 10

    /// Nil for a version that nobody defined yet
    let layout: ID3v2Layout?
    let isUnsynchronised: Bool
    let hasExtendedHeader: Bool
    let contentSize: Int
    let tagSize: Int

    init?(_ bytes: Data) {
        guard bytes.starts(with: ID3v2.marker),
            let version = bytes.integer(UInt8.self, at: 3, .big),
            let flags = bytes.integer(UInt8.self, at: 5, .big),
            let size = bytes.integer(UInt32.self, at: 6, .big).flatMap(\.synchsafe)
        else {
            return nil
        }
        let hasSecondFlag = flags & 0x40 != 0
        // In version 2.2 this flag is for a compression that nobody defined
        self.layout = version == 2 && hasSecondFlag ? nil : ID3v2Layout(version: version)
        self.isUnsynchronised = flags & 0x80 != 0
        self.hasExtendedHeader = version > 2 && hasSecondFlag
        self.contentSize = size
        // The footer of version 2.4 is a copy of the header
        self.tagSize = Self.length + size + (version == 4 && flags & 0x10 != 0 ? Self.length : 0)
    }
}

/// How a version writes its frames
enum ID3v2Layout {
    case v22, v23, v24

    init?(version: UInt8) {
        switch version {
            case 2: self = .v22
            case 3: self = .v23
            case 4: self = .v24
            default: return nil
        }
    }

    var nameLength: Int { self == .v22 ? 3 : 4 }
    var headerLength: Int { self == .v22 ? 6 : 10 }
}

extension UInt32 {
    /// A size in the lower seven bits of each byte, or nil if a higher bit is set
    var synchsafe: Int? {
        guard self & 0x8080_8080 == 0 else {
            return nil
        }
        return Int(
            self & 0x7F | self >> 1 & 0x3F80 | self >> 2 & 0x1F_C000 | self >> 3 & 0xFE0_0000)
    }
}

extension Data {
    /// The bytes without the zero that is after each 255, put there so that no player takes
    /// them for sound
    var synchronised: Data {
        Data(zip([0] + self, self).lazy.filter { $0 != 255 || $1 != 0 }.map(\.1))
    }
}
