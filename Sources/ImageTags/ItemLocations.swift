import BytesReader
import FP
import Foundation

/// The `iloc` box of a HEIF file, which says where the pieces of each item are.
///
/// The box also says how many bytes each of its numbers has, so this reads the widths first.
struct ItemLocations {
    /// The places of one item.
    struct Location {
        /// The number of the item.
        let item: Int
        /// The way in which offsets count: from the file, from the `idat` box, or from an item.
        let method: Int
        /// The number of the file that contains the bytes, or 0 for this file.
        let otherFile: Int
        let pieces: [ItemExtents.Piece]
    }

    /// The width of each number in the box, in bytes. A number with no bytes has the value 0.
    private struct Widths {
        let item: Int
        let method: Int
        let base: Int
        let index: Int
        let offset: Int
        let length: Int
    }

    private let widths: Widths
    /// The number of items.
    let count: Int
    /// The numbers in the box, from the first item.
    let fields: BigEndianFields

    /// Reads the start of the box, up to the first item.
    ///
    /// - Parameter bytes: The content of the box.
    /// - Returns: The locations, or `nil` if the box is damaged or has a version that is not known.
    static func read(_ bytes: Data) -> ItemLocations? {
        var fields = BigEndianFields(bytes)
        guard let version = fields.next(bytes: 1), version <= 2, fields.next(bytes: 3) != nil,
            let widths = fields.next(bytes: 2), let count = fields.next(bytes: version < 2 ? 2 : 4)
        else {
            return nil
        }
        return ItemLocations(
            widths: Widths(
                item: version < 2 ? 2 : 4, method: version == 0 ? 0 : 2, base: widths >> 4 & 0xF,
                index: version == 0 ? 0 : widths & 0xF, offset: widths >> 12 & 0xF,
                length: widths >> 8 & 0xF),
            count: count, fields: fields)
    }

    /// Reads one location.
    ///
    /// - Parameter fields: The numbers in the box, from the start of the location.
    /// - Returns: The location and the numbers after it.
    func next(in fields: BigEndianFields) -> Result<(Location, BigEndianFields), MediaTagsError> {
        var fields = fields
        guard let item = fields.next(bytes: widths.item),
            let method = fields.next(bytes: widths.method),
            let otherFile = fields.next(bytes: 2), let base = fields.next(bytes: widths.base),
            let count = fields.next(bytes: 2),
            // If a piece has no bytes in the box, a damaged count costs nothing and has no limit
            count <= 1 || widths.index + widths.offset + widths.length > 0,
            let pieces = (0..<count).map({ _ in piece(&fields, base: base) }).sequence()
        else {
            return .failure(.damaged)
        }
        return .success(
            (Location(item: item, method: method, otherFile: otherFile, pieces: pieces), fields))
    }

    /// Reads one piece. The result is `nil` if a number is missing or too large.
    private func piece(_ fields: inout BigEndianFields, base: Int) -> ItemExtents.Piece? {
        guard fields.next(bytes: widths.index) != nil,
            let offset = fields.next(bytes: widths.offset),
            let length = fields.next(bytes: widths.length)
        else {
            return nil
        }
        let (start, overflow) = base.addingReportingOverflow(offset)
        return overflow ? nil : ItemExtents.Piece(offset: start, length: length)
    }
}

/// Reads big-endian numbers of different widths, one after another.
struct BigEndianFields {
    private let bytes: Data
    /// The offset where the next number starts.
    private var offset = 0

    init(_ bytes: Data) {
        self.bytes = bytes
    }

    /// Reads the next number.
    ///
    /// - Parameter width: The number of bytes. A number with no bytes has the value 0.
    /// - Returns: The number, or `nil` if bytes are missing or the number is too large for `Int`.
    mutating func next(bytes width: Int) -> Int? {
        guard width <= 8, width <= bytes.count - offset else {
            return nil
        }
        defer { offset += width }
        return Int(
            exactly: bytes.withUnsafeBytes { bytes in
                bytes[offset..<offset + width].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            })
    }
}
