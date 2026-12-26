import FP
import Foundation
import MediaBytes

/// The tags of WMA files. Their header is a list of objects, each with an identifier of 16
/// bytes. One object holds the title and the artist, and another holds all other values by
/// name.
enum ASF {
    static let marker = Data([
        0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0, 0xAA, 0, 0x62, 0xCE, 0x6C,
    ])
    private static let description = Data([
        0x33, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0, 0xAA, 0, 0x62, 0xCE, 0x6C,
    ])
    private static let moreValues = Data([
        0x40, 0xA4, 0xD0, 0xD2, 0x07, 0xE3, 0xD2, 0x11, 0x97, 0xF0, 0, 0xA0, 0xC9, 0x5E, 0xA8, 0x50,
    ])

    static let names = TagNames(
        title: ["TITLE"], artist: ["AUTHOR"], album: ["WM/ALBUMTITLE"],
        albumArtist: ["WM/ALBUMARTIST"], track: ["WM/TRACKNUMBER"], disc: ["WM/PARTOFSET"],
        date: ["WM/YEAR", "DATE"], genre: ["WM/GENRE"], composer: ["WM/COMPOSER"])
    private static let wanted = names.all

    private struct Object {
        /// An identifier and a length of eight bytes
        static let headerLength = 24

        let identifier: Data
        let content: ByteSection
    }

    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        // The header is an object too, whose other objects follow a count and two bytes more
        object(in: file, at: 0)
            .flatMap { header in objects(in: header.content, from: 6) }
            .flatMap { objects in objects.traverse(texts) }
            .map { texts in MusicTags(texts.flatMap(\.self), names) }
    }

    private static func objects(in header: ByteSection, from start: Int) -> Result<
        [Object], MediaTagsError
    > {
        unfold(from: start) { offset in
            guard header.size - offset >= Object.headerLength else {
                return .success(nil)
            }
            return object(in: header, at: offset).map { object in
                (object, offset + Object.headerLength + object.content.size)
            }
        }
    }

    private static func object(in section: ByteSection, at offset: Int) -> Result<
        Object, MediaTagsError
    > {
        section.read(at: offset, count: Object.headerLength)
            .bind { header in
                // Counts the header too
                Result.fromOptional(
                    header.integer(UInt64.self, at: 16, .little).flatMap(Int.init(exactly:)),
                    error: .damaged)
            }
            .bind { _, length in
                section.section(
                    at: offset + Object.headerLength, count: length - Object.headerLength)
            }
            .map { header, _, content in Object(identifier: header.prefix(16), content: content) }
    }

    private static func texts(of object: Object) -> Result<[TagText], MediaTagsError> {
        switch object.identifier {
            case description: titleAndArtist(in: object.content)
            case moreValues: values(in: object.content)
            default: .success([])
        }
    }

    /// Five lengths, and then the five texts, of which the first two are wanted
    private static func titleAndArtist(in content: ByteSection) -> Result<
        [TagText], MediaTagsError
    > {
        content.integer(UInt16.self, at: 0, .little).map(Int.init)
            .bind { _ in content.integer(UInt16.self, at: 2, .little).map(Int.init) }
            .bind { title, _ in content.read(at: 10, count: title) }
            .bind { title, artist, _ in content.read(at: 10 + title, count: artist) }
            .map { _, _, title, artist in
                [
                    TagText(name: "TITLE", text: title.text(.utf16(.little))),
                    TagText(name: "AUTHOR", text: artist.text(.utf16(.little))),
                ]
                .compact()
            }
    }

    /// A count, and then each name and its value
    private static func values(in content: ByteSection) -> Result<[TagText], MediaTagsError> {
        content.integer(UInt16.self, at: 0, .little)
            .flatMap { count in
                unfold(from: (offset: 2, left: Int(count))) { offset, left in
                    left == 0
                        ? .success(nil)
                        : value(in: content, at: offset).map { text, next in
                            (text, (next, left - 1))
                        }
                }
            }
            .map { $0.compact() }
    }

    /// The value at `offset`, if it is one of the wanted, and where the next one starts: the
    /// length of the name, the name, the type of the value, its length, and the value
    private static func value(in content: ByteSection, at offset: Int) -> Result<
        (TagText?, next: Int), MediaTagsError
    > {
        content.integer(UInt16.self, at: offset, .little).map(Int.init)
            .bind { nameLength in content.read(at: offset + 2, count: nameLength + 4) }
            .bind { nameLength, start in
                Result.fromOptional(
                    start.integer(UInt16.self, at: nameLength + 2, .little).map(Int.init),
                    error: .damaged)
            }
            .bind { nameLength, _, length in
                content.section(at: offset + 2 + nameLength + 4, count: length)
            }
            .bind { nameLength, start, _, value in
                text(
                    of: value, type: start.integer(UInt16.self, at: nameLength, .little),
                    name: start.prefix(nameLength).text(.utf16(.little))?.uppercased())
            }
            .map { nameLength, _, length, _, text in (text, offset + 2 + nameLength + 4 + length) }
    }

    private static func text(of value: ByteSection, type: UInt16?, name: String?) -> Result<
        TagText?, MediaTagsError
    > {
        guard let name, wanted.contains(name) else {
            return .success(nil)
        }
        return value.readAll().map { bytes in
            let text: String? =
                switch type {
                    case 0: bytes.text(.utf16(.little))
                    case 3: bytes.integer(UInt32.self, at: 0, .little).map(String.init)
                    case 4: bytes.integer(UInt64.self, at: 0, .little).map(String.init)
                    case 5: bytes.integer(UInt16.self, at: 0, .little).map(String.init)
                    // Bytes, or a yes or no
                    default: nil
                }
            return TagText(name: name, text: text)
        }
    }
}
