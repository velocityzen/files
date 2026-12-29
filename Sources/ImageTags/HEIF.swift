import Bytes
import BytesReader
import FP

/// Finds the EXIF block in HEIC and AVIF files.
///
/// These files contain numbered items, such as the image, its preview and the EXIF block. One box
/// lists the type of each item, and another box lists where the bytes of each item are.
enum HEIF {
    /// Finds the EXIF block of a file.
    ///
    /// - Returns: The block, or `nil` if the file has none.
    static func exif(in file: ByteSection) -> Result<ByteSection?, ByteReaderError> {
        file.chunk(named: "meta", layout: .iso)
            // The `meta` box starts with a version of four bytes
            .mapFound { meta in meta.chunks(layout: .iso, from: 4) }
            .map { boxes in boxes.flatMap(ItemBoxes.init) }
            .flatMapFound { boxes in exifItem(in: file, boxes) }
            .mapFound(block)
    }

    /// The boxes in `meta` that are necessary to find an item.
    private struct ItemBoxes {
        /// The number and the type of each item, from the `iinf` box.
        let names: ByteSection
        /// The place of each item, from the `iloc` box.
        let locations: ByteSection
        /// The content of small items, from the `idat` box.
        let data: ByteSection?

        /// Finds the boxes. The result is `nil` if the image has no items.
        init?(_ boxes: [Chunk]) {
            let content = { (name: ChunkName) in boxes.first { $0.name == name }?.content }
            guard let names = content("iinf"), let locations = content("iloc") else {
                return nil
            }
            self.names = names
            self.locations = locations
            self.data = content("idat")
        }
    }

    /// Finds the item that contains the EXIF block.
    private static func exifItem(in file: ByteSection, _ boxes: ItemBoxes) -> Result<
        ByteSection?, ByteReaderError
    > {
        exifNumber(in: boxes.names)
            .mapFound { item in
                boxes.locations.readAll().flatMap { ItemLocations.find(item, in: $0) }
            }
            .mapFound { location in content(location, file: file, data: boxes.data) }
    }

    /// Finds the number of the item that contains the EXIF block.
    private static func exifNumber(in list: ByteSection) -> Result<UInt32?, ByteReaderError> {
        list.decode(at: 0, upTo: 1) { version in version.byte(at: 0) == 0 ? 6 : 8 }
            // The number of items follows the version. It has two bytes in version 0, and four
            // bytes in later versions.
            .flatMap { start in list.chunks(layout: .iso, from: start) }
            .map { entries in entries.filter { $0.name == "infe" } }
            .flatMap { entries in
                entries.firstValue { $0.content.decode(at: 0, upTo: 14, exifNumber) }
            }
    }

    /// Returns the number of an item if its type is `Exif`, or `nil` for any other type.
    ///
    /// Two bytes about encryption are between the number and the type. Entries before version 2
    /// have no type.
    ///
    /// - Parameter entry: The first bytes of an `infe` box.
    private static func exifNumber(_ entry: RawSpan) -> UInt32? {
        switch entry.byte(at: 0) {
            case 2 where entry.name(at: 8) == "Exif":
                entry.integer(UInt16.self, at: 4, order: .bigEndian).map(UInt32.init)
            case 3 where entry.name(at: 10) == "Exif":
                entry.integer(UInt32.self, at: 4, order: .bigEndian)
            default: nil
        }
    }

    /// Returns the content of an item as one section. This reads nothing from the file.
    ///
    /// - Parameters:
    ///   - location: The places of the item.
    ///   - file: The whole file.
    ///   - data: The content of the `idat` box, if the file has one.
    private static func content(
        _ location: ItemLocations.Location, file: ByteSection, data: ByteSection?
    ) -> Result<ByteSection, ByteReaderError> {
        let source: ByteSection? =
            switch (location.otherFile, location.method & 0xF) {
                case (0, 0): file
                case (0, 1): data
                // No program writes an EXIF block in another file or in another item
                default: nil
            }
        guard let source, let first = location.pieces.first else {
            return .failure(.damaged)
        }
        // If there is only one piece, a length of zero means that it continues to the end
        guard location.pieces.count > 1 || first.length > 0 else {
            return source.section(from: first.offset)
        }
        return location.pieces
            .traverse { source.section(at: $0.offset, count: $0.length) }
            .flatMap(ByteSection.joined)
    }

    /// Returns the EXIF block in an item.
    ///
    /// The item starts with a number of four bytes, which says how many bytes to skip after it.
    private static func block(_ item: ByteSection) -> Result<ByteSection, ByteReaderError> {
        item.integer(UInt32.self, at: 0, order: .bigEndian)
            .bind { _ in item.section(from: 4) }
            .flatMap { skipped, rest in rest.section(from: Int(skipped)) }
    }
}
