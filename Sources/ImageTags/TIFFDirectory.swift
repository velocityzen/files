import FP
import Foundation
import MediaBytes

/// One directory of a TIFF structure: numbered values, or where to find them. EXIF is such a
/// structure, wherever an image format keeps it.
struct TIFFDirectory {
    private struct Entry {
        let type: UInt16
        let count: Int
        /// The value itself where it fits in four bytes, or its offset
        let value: Data
    }

    private let block: ByteSection
    private let order: ByteOrder
    private let entries: [UInt16: Entry]

    /// The byte order that a TIFF header names, or nil if the bytes are not one. The raw files
    /// of Panasonic and Olympus have the structure of TIFF and headers of their own.
    static func order(of header: Data) -> ByteOrder? {
        switch Array(header.prefix(4)) {
            case [0x49, 0x49, 42, 0], rw2, orf, orfOfSmallCameras: .little
            case [0x4D, 0x4D, 0, 42], orfOfOldCameras: .big
            default: nil
        }
    }

    private static let rw2: [UInt8] = [0x49, 0x49, 0x55, 0]
    private static let orf = Array("IIRO".utf8)
    private static let orfOfSmallCameras = Array("IIRS".utf8)
    private static let orfOfOldCameras = Array("MMOR".utf8)

    /// The first directory of the structure that fills `block`
    static func first(in block: ByteSection) -> Result<TIFFDirectory, MediaTagsError> {
        block.read(at: 0, count: 8).flatMap { header in
            guard let order = order(of: header),
                let offset = header.integer(UInt32.self, at: 4, order)
            else {
                return .failure(.damaged)
            }
            return read(from: block, at: Int(offset), order)
        }
    }

    private static func read(
        from block: ByteSection, at offset: Int, _ order: ByteOrder
    ) -> Result<TIFFDirectory, MediaTagsError> {
        block.read(at: offset, count: 2).flatMap { bytes in
            let count = bytes.integer(UInt16.self, at: 0, order).map(Int.init) ?? 0
            return block.read(at: offset + 2, count: count * entrySize).map { bytes in
                let entries = (0..<count).compactMap { entry(in: bytes, at: $0, order) }
                return TIFFDirectory(
                    block: block, order: order,
                    entries: Dictionary(entries, uniquingKeysWith: { first, _ in first }))
            }
        }
    }

    private static let entrySize = 12

    private static func entry(in bytes: Data, at index: Int, _ order: ByteOrder)
        -> (UInt16, Entry)?
    {
        let start = index * entrySize
        guard let tag = bytes.integer(UInt16.self, at: start, order),
            let type = bytes.integer(UInt16.self, at: start + 2, order),
            let count = bytes.integer(UInt32.self, at: start + 4, order),
            let value = bytes.bytes(at: start + 8, count: 4)
        else {
            return nil
        }
        return (tag, Entry(type: type, count: Int(count), value: value))
    }

    /// The directory that a value points to, or nil if there is no such value. Only one step
    /// is taken from the first directory, so a file that points back to itself ends too.
    func directory(_ tag: UInt16) -> Result<TIFFDirectory?, MediaTagsError> {
        Result.success(entries[tag]?.value.integer(UInt32.self, at: 0, order))
            .mapFound { offset in Self.read(from: block, at: Int(offset), order) }
    }

    /// The text of a value, or nil if there is none. Text is meant to be ASCII, but cameras
    /// and editors write UTF-8 and Latin-1 there too.
    func text(_ tag: UInt16) -> Result<String?, MediaTagsError> {
        Result.success(entries[tag].flatMap { Self.textTypes.contains($0.type) ? $0 : nil })
            .mapFound(bytes)
            .map { bytes in bytes?.text(.utf8) ?? bytes?.text(.latin1) }
    }

    /// ASCII, plain bytes, bytes of no type, and the UTF-8 of EXIF 3
    private static let textTypes: Set<UInt16> = [2, 1, 7, 129]

    private func bytes(_ entry: Entry) -> Result<Data, MediaTagsError> {
        guard entry.count > 4 else {
            return .success(entry.value.prefix(entry.count))
        }
        return Result.fromOptional(entry.value.integer(UInt32.self, at: 0, order), error: .damaged)
            .flatMap { block.read(at: Int($0), count: entry.count) }
    }
}
