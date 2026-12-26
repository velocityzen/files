import FP
import Foundation
import MediaBytes

/// Where the bytes of one HEIF item are
struct ItemExtents {
    enum Source {
        /// Offsets count from the start of the file
        case file
        /// They count from the start of the `idat` box
        case data
    }

    struct Piece {
        let offset: Int
        let length: Int
    }

    let source: Source
    let pieces: [Piece]

    /// Reads the content of an `iloc` box up to the item. It is damaged if the item is not in
    /// it, if it ends too early, or if it keeps the item in another file.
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

    /// Nil if the bytes are in another file, or in another item, which no EXIF block is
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
