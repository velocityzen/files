import Bytes
import BytesReader
import FP

/// One directory of a TIFF structure, which is a list of numbered values.
///
/// An EXIF block is a TIFF structure in all image formats.
struct TIFFDirectory {
    /// One value in the directory.
    private struct Entry {
        /// The type of the value, such as text or a number.
        let type: UInt16
        /// The number of elements in the value, such as the bytes of a text.
        let count: Int
        /// The value itself if it fits in four bytes, or else its offset.
        let value: InlineArray<4, UInt8>
    }

    /// The whole TIFF structure. Offsets count from its start.
    private let block: ByteSection
    private let order: ByteOrder
    /// The entries of the directory, by the number of the value.
    private let entries: [UInt16: Entry]

    /// Returns the byte order that a TIFF header specifies.
    ///
    /// The raw files of Panasonic and Olympus also have the structure of TIFF, but with different
    /// headers.
    ///
    /// - Parameter header: The first bytes of the structure.
    /// - Returns: The byte order, or `nil` if the bytes are not a TIFF header.
    static func order(of header: RawSpan) -> ByteOrder? {
        switch [UInt8](copying: header.extracting(first: 4)) {
            case [0x49, 0x49, 42, 0], rw2, orf, orfOfSmallCameras: .littleEndian
            case [0x4D, 0x4D, 0, 42], orfOfOldCameras: .bigEndian
            default: nil
        }
    }

    private static let rw2: [UInt8] = [0x49, 0x49, 0x55, 0]
    private static let orf = Array("IIRO".utf8)
    private static let orfOfSmallCameras = Array("IIRS".utf8)
    private static let orfOfOldCameras = Array("MMOR".utf8)

    /// Reads the first directory of a TIFF structure.
    ///
    /// - Parameter block: The structure, from the first byte of its header.
    static func first(in block: ByteSection) -> Result<TIFFDirectory, ByteReaderError> {
        block.decode(at: 0, upTo: 8) { header in
            order(of: header).flatMap { order in
                header.integer(UInt32.self, at: 4, order: order).map { (Int($0), order) }
            }
        }
        .flatMap { .fromOptional($0, error: .damaged) }
        .flatMap { offset, order in read(from: block, at: offset, order) }
    }

    /// Reads the directory at an offset. If a number occurs twice, the first value counts.
    private static func read(
        from block: ByteSection, at offset: Int, _ order: ByteOrder
    ) -> Result<TIFFDirectory, ByteReaderError> {
        block.integer(UInt16.self, at: offset, order: order).map(Int.init)
            .bind { count in block.section(at: offset + 2, count: count * entrySize) }
            .flatMap { count, list in
                list.decode { bytes in
                    let entries = (0..<count).compactMap { entry(in: bytes, at: $0, order) }
                    return TIFFDirectory(
                        block: block, order: order,
                        entries: Dictionary(entries, uniquingKeysWith: { first, _ in first }))
                }
            }
    }

    /// The size of one entry in the file, in bytes.
    private static let entrySize = 12

    /// Decodes the entry at an index and returns it with its number.
    private static func entry(in bytes: RawSpan, at index: Int, _ order: ByteOrder)
        -> (UInt16, Entry)?
    {
        let start = index * entrySize
        guard let tag = bytes.integer(UInt16.self, at: start, order: order),
            let type = bytes.integer(UInt16.self, at: start + 2, order: order),
            let count = bytes.integer(UInt32.self, at: start + 4, order: order),
            start + entrySize <= bytes.byteCount
        else {
            return nil
        }
        let value = bytes.load(fromByteOffset: start + 8, as: InlineArray<4, UInt8>.self)
        return (tag, Entry(type: type, count: Int(count), value: value))
    }

    /// Reads the directory to which a value points.
    ///
    /// The parser follows only one such value from the first directory. It therefore always ends,
    /// also for a damaged file in which a directory points to itself.
    ///
    /// - Parameter tag: The number of the value.
    /// - Returns: The directory, or `nil` if this directory has no such value.
    func directory(_ tag: UInt16) -> Result<TIFFDirectory?, ByteReaderError> {
        Result.success(entries[tag].map(offset))
            .mapFound { offset in Self.read(from: block, at: offset, order) }
    }

    /// Reads the text of a value.
    ///
    /// The standard permits only ASCII, but cameras and image editors also write UTF-8 and
    /// Latin-1.
    ///
    /// - Parameter tag: The number of the value.
    /// - Returns: The text, or `nil` if this directory has no text with this number.
    func text(_ tag: UInt16) -> Result<String?, ByteReaderError> {
        Result.success(entries[tag].flatMap { Self.textTypes.contains($0.type) ? $0 : nil })
            .flatMapFound(text)
    }

    /// The types of values that can contain text: ASCII, bytes, bytes without a type, and UTF-8.
    private static let textTypes: Set<UInt16> = [2, 1, 7, 129]

    /// Reads the text of a value, from the entry itself or from the offset in it.
    private func text(_ entry: Entry) -> Result<String?, ByteReaderError> {
        guard entry.count > 4 else {
            let bytes = entry.value.span.bytes
            return .success(Self.text(bytes.extracting(first: entry.count)))
        }
        return block.section(at: offset(entry), count: entry.count)
            .flatMap { value in value.decode(Self.text) }
    }

    /// Decodes text in UTF-8, or else in Latin-1.
    private static func text(_ bytes: RawSpan) -> String? {
        bytes.text(encoding: .utf8) ?? bytes.text(encoding: .isoLatin1)
    }

    /// Returns the offset that is in an entry in place of its value.
    private func offset(_ entry: Entry) -> Int {
        Int(entry.value.span.bytes.load(fromByteOffset: 0, as: UInt32.self, order))
    }
}
