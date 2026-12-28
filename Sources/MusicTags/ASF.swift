import Bytes
import BytesReader
import FP

/// Reads the tags of WMA files, which use the ASF format.
///
/// The header of a file is a list of objects. Each object has an identifier of 16 bytes. One
/// object contains the title and the artist, and another contains all other values with their
/// names.
enum ASF {
    /// The identifier of the header, which is at the start of each file.
    static let marker: [UInt8] = [
        0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0, 0xAA, 0, 0x62, 0xCE, 0x6C,
    ]
    /// The identifier of the object with the title and the artist.
    private static let description: [UInt8] = [
        0x33, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0, 0xAA, 0, 0x62, 0xCE, 0x6C,
    ]
    /// The identifier of the object with all other values.
    private static let moreValues: [UInt8] = [
        0x40, 0xA4, 0xD0, 0xD2, 0x07, 0xE3, 0xD2, 0x11, 0x97, 0xF0, 0, 0xA0, 0xC9, 0x5E, 0xA8, 0x50,
    ]

    /// The names of the values. The parser gives the names `TITLE` and `AUTHOR` to the title and
    /// the artist, because they have no name in the file.
    static let names = TagNames(
        title: ["TITLE"], artist: ["AUTHOR"], album: ["WM/ALBUMTITLE"],
        albumArtist: ["WM/ALBUMARTIST"], track: ["WM/TRACKNUMBER"], disc: ["WM/PARTOFSET"],
        date: ["WM/YEAR", "DATE"], genre: ["WM/GENRE"], composer: ["WM/COMPOSER"])
    private static let wanted = names.all

    /// One object of the header.
    private struct Object {
        /// The length of the start of an object: the identifier and a length of eight bytes.
        static let headerLength = 24

        let identifier: [UInt8]
        let content: ByteSection
    }

    /// Reads the tags of a file.
    static func tags(in file: ByteSection) -> Result<MusicTags, ByteReaderError> {
        // The header is also an object. Six bytes come before the objects in it.
        object(in: file, at: 0)
            .flatMap { header in objects(in: header.content, from: 6) }
            .flatMap { objects in objects.traverse(texts) }
            .map { texts in MusicTags(texts.flatMap(\.self), names) }
    }

    /// Lists the objects in the header. This reads only the start of each object.
    private static func objects(in header: ByteSection, from start: Int) -> Result<
        [Object], ByteReaderError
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

    /// Reads the start of the object at `offset`.
    private static func object(in section: ByteSection, at offset: Int) -> Result<
        Object, ByteReaderError
    > {
        section.decode(at: offset, upTo: Object.headerLength) { header in
            // The length includes the start of the object
            header.integer(at: 16, count: 8, order: .littleEndian).map { length in
                (identifier: [UInt8](copying: header.extracting(first: 16)), length: length)
            }
        }
        .flatMap { .fromOptional($0, error: .damaged) }
        .flatMap { identifier, length in
            section.section(at: offset + Object.headerLength, count: length - Object.headerLength)
                .map { content in Object(identifier: identifier, content: content) }
        }
    }

    /// Reads the wanted texts of an object. The result is empty for an object without tags.
    private static func texts(of object: Object) -> Result<[TagText], ByteReaderError> {
        switch object.identifier {
            case description: titleAndArtist(in: object.content)
            case moreValues: values(in: object.content)
            default: .success([])
        }
    }

    /// Reads the title and the artist.
    ///
    /// The object contains five lengths and then five texts. The title and the artist are the first
    /// two texts.
    private static func titleAndArtist(in content: ByteSection) -> Result<
        [TagText], ByteReaderError
    > {
        content.integer(UInt16.self, at: 0, order: .littleEndian).map(Int.init)
            .bind { _ in content.integer(UInt16.self, at: 2, order: .littleEndian).map(Int.init) }
            .bind { title, _ in content.section(at: 10, count: title) }
            .bind { title, artist, _ in content.section(at: 10 + title, count: artist) }
            .flatMap { _, _, title, artist in
                [("TITLE", title), ("AUTHOR", artist)].traverse { name, value in
                    value.decode { bytes in
                        TagText(name: name, text: bytes.text(encoding: .utf16LittleEndian))
                    }
                }
            }
            .map { $0.compact() }
    }

    /// Reads the wanted values in a list. The number of values comes first.
    private static func values(in content: ByteSection) -> Result<[TagText], ByteReaderError> {
        content.integer(UInt16.self, at: 0, order: .littleEndian)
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

    /// Reads the value at `offset`.
    ///
    /// - Returns: The text, or `nil` if the value is not wanted, with the offset of the next entry.
    private static func value(in content: ByteSection, at offset: Int) -> Result<
        (TagText?, next: Int), ByteReaderError
    > {
        content.integer(UInt16.self, at: offset, order: .littleEndian).map(Int.init)
            .flatMap { nameLength in
                content.decode(at: offset + 2, upTo: nameLength + 4) {
                    ValueStart($0, nameLength: nameLength)
                }
            }
            .flatMap { .fromOptional($0, error: .damaged) }
            .bind { start in
                content.section(at: offset + 2 + start.length, count: start.valueLength)
            }
            .bind { start, value in text(of: value, start) }
            .map { start, value, text in (text, offset + 2 + start.length + value.size) }
    }

    /// Reads a value as text, or `nil` if it is not wanted.
    private static func text(of value: ByteSection, _ start: ValueStart) -> Result<
        TagText?, ByteReaderError
    > {
        guard let name = start.name, wanted.contains(name) else {
            return .success(nil)
        }
        return value.decode { bytes in
            let text: String? =
                switch start.type {
                    case 0: bytes.text(encoding: .utf16LittleEndian)
                    case 3:
                        bytes.integer(UInt32.self, at: 0, order: .littleEndian).map(String.init)
                    case 4:
                        bytes.integer(UInt64.self, at: 0, order: .littleEndian).map(String.init)
                    case 5:
                        bytes.integer(UInt16.self, at: 0, order: .littleEndian).map(String.init)
                    // Binary data or a Boolean value
                    default: nil
                }
            return TagText(name: name, text: text)
        }
    }

    /// The part of an entry between the length of its name and its value.
    ///
    /// It contains the name, the type of the value, and the length of the value.
    private struct ValueStart {
        /// The name in uppercase, or `nil` if it is not valid text.
        let name: String?
        /// The number of the type of the value, such as 0 for text.
        let type: UInt16
        /// The length of the value, in bytes.
        let valueLength: Int
        /// The length of this part, in bytes.
        let length: Int

        /// Decodes the start of an entry. The result is `nil` if the bytes end too early.
        init?(_ bytes: RawSpan, nameLength: Int) {
            guard let type = bytes.integer(UInt16.self, at: nameLength, order: .littleEndian),
                let valueLength = bytes.integer(
                    UInt16.self, at: nameLength + 2, order: .littleEndian)
            else {
                return nil
            }
            self.name = bytes.extracting(first: nameLength)
                .text(encoding: .utf16LittleEndian)?.uppercased()
            self.type = type
            self.valueLength = Int(valueLength)
            self.length = nameLength + 4
        }
    }
}
