import BytesReader
import FP
import Foundation

/// The places of the bytes of one item in a HEIF file.
struct ItemExtents {
    /// The point from which the offsets of an item count.
    enum Source {
        /// The start of the file.
        case file
        /// The start of the content of the `idat` box.
        case data
    }

    /// One part of an item.
    struct Piece {
        /// The offset of the first byte, from the start of the source.
        let offset: Int
        /// The number of bytes.
        let length: Int
    }

    let source: Source
    /// The parts of the item, in the order in which they belong together.
    let pieces: [Piece]

    /// Finds the places of an item in an `iloc` box.
    ///
    /// - Parameters:
    ///   - item: The number of the item.
    ///   - bytes: The content of the `iloc` box.
    /// - Returns: The places, or ``MediaTagsError/damaged`` if the box does not contain the item,
    ///   if it ends too early, or if the item is in another file.
    static func find(_ item: UInt32, in bytes: Data) -> Result<ItemExtents, MediaTagsError> {
        Result.fromOptional(ItemLocations.read(bytes), error: .damaged).flatMap { locations in
            unfold(from: (locations.fields, left: locations.count), until: { $0.item == item }) {
                fields, left in
                left == 0
                    ? .success(nil)
                    : locations.next(in: fields).map { ($0, ($1, left: left - 1)) }
            }
        }
        .map { locations in locations.last { $0.item == item }.flatMap(ItemExtents.init) }
        .flatMap { .fromOptional($0, error: .damaged) }
    }

    /// Converts a location in the box to places in the file.
    ///
    /// The result is `nil` if the bytes are in another file or in another item. No program writes
    /// an EXIF block in this way.
    private init?(_ location: ItemLocations.Location) {
        guard location.otherFile == 0 else {
            return nil
        }
        switch location.method & 0xF {
            case 0: self.source = .file
            case 1: self.source = .data
            default: return nil
        }
        self.pieces = location.pieces
    }
}
