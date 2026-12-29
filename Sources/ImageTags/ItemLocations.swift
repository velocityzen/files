import Bytes
import FP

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
        /// The parts of the item, in the order in which they belong together.
        let pieces: [Piece]
    }

    /// One part of an item.
    struct Piece {
        /// The offset of the first byte.
        let offset: Int
        /// The number of bytes.
        let length: Int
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
    private let count: Int
    /// The numbers in the box, from the first item.
    private let fields: BigEndianFields

    /// Finds the places of an item.
    ///
    /// - Parameters:
    ///   - item: The number of the item.
    ///   - bytes: The content of the box.
    /// - Returns: The places, or `ByteReaderError.damaged` if the box does not contain the item or
    ///   ends too early.
    static func find(_ item: UInt32, in bytes: [UInt8]) -> Result<Location, ByteReaderError> {
        Result.fromOptional(read(bytes), error: .damaged).flatMap { locations in
            unfold(from: (locations.fields, left: locations.count), until: { $0.item == item }) {
                fields, left in
                left == 0
                    ? .success(nil)
                    : locations.next(in: fields).map { ($0, ($1, left: left - 1)) }
            }
        }
        .flatMap { .fromOptional($0.last { $0.item == item }, error: .damaged) }
    }

    /// Reads the start of the box, up to the first item.
    ///
    /// - Parameter bytes: The content of the box.
    /// - Returns: The locations, or `nil` if the box is damaged or has a version that is not known.
    private static func read(_ bytes: [UInt8]) -> ItemLocations? {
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
    private func next(
        in fields: BigEndianFields
    ) -> Result<(Location, BigEndianFields), ByteReaderError> {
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
    private func piece(_ fields: inout BigEndianFields, base: Int) -> Piece? {
        guard fields.next(bytes: widths.index) != nil,
            let offset = fields.next(bytes: widths.offset),
            let length = fields.next(bytes: widths.length)
        else {
            return nil
        }
        let (start, overflow) = base.addingReportingOverflow(offset)
        return overflow ? nil : Piece(offset: start, length: length)
    }
}

/// Reads big-endian numbers of different widths, one after another.
struct BigEndianFields {
    private let bytes: [UInt8]
    /// The offset where the next number starts.
    private var offset = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Reads the next number.
    ///
    /// - Parameter width: The number of bytes. A number with no bytes has the value 0.
    /// - Returns: The number, or `nil` if bytes are missing or the number is too large for `Int`.
    mutating func next(bytes width: Int) -> Int? {
        guard width > 0 else {
            return 0
        }
        defer { offset += width }
        return bytes.span.bytes.integer(at: offset, count: width, order: .bigEndian)
    }
}
