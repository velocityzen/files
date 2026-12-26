import FP
import Foundation
import MediaBytes

/// HEIC and AVIF files hold numbered items, such as the image, its preview and the EXIF block.
/// One list names them and another says where they are.
enum HEIF {
    static func exif(in file: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        file.chunk("meta", .iso)
            // A version comes before the first box in `meta`
            .mapFound { meta in meta.chunks(.iso, from: 4) }
            .map { boxes in boxes.flatMap(ItemBoxes.init) }
            .flatMapFound { boxes in exifItem(in: file, boxes) }
            .mapFound(block)
    }

    /// The boxes in `meta` that lead to an item
    private struct ItemBoxes {
        let names: ByteSection
        let locations: ByteSection
        /// The content of some items
        let data: ByteSection?

        /// Nil for an image without items
        init?(_ boxes: [Chunk]) {
            let content = { (name: String) in boxes.first { $0.name == name }?.content }
            guard let names = content("iinf"), let locations = content("iloc") else {
                return nil
            }
            self.names = names
            self.locations = locations
            self.data = content("idat")
        }
    }

    private static func exifItem(in file: ByteSection, _ boxes: ItemBoxes) -> Result<
        ByteSection?, MediaTagsError
    > {
        exifNumber(in: boxes.names)
            .mapFound { item in
                boxes.locations.readAll().flatMap { ItemExtents.find(item, in: $0) }
            }
            .mapFound { extents in content(extents, file: file, data: boxes.data) }
    }

    /// The number of the item that holds EXIF
    private static func exifNumber(in list: ByteSection) -> Result<UInt32?, MediaTagsError> {
        list.read(at: 0, upTo: 8)
            // The count of items after the version is as wide as the version says
            .flatMap { header in list.chunks(.iso, from: header.first == 0 ? 6 : 8) }
            .map { entries in entries.filter { $0.name == "infe" } }
            .flatMap { entries in
                entries.firstValue { $0.content.read(at: 0, upTo: 14).map(exifNumber) }
            }
    }

    /// The number in an entry that has the type `Exif`. Two bytes of protection are between
    /// them. Older versions have no type.
    private static func exifNumber(_ entry: Data) -> UInt32? {
        switch entry.first {
            case 2 where entry.name(at: 8) == "Exif":
                entry.integer(UInt16.self, at: 4, .big).map(UInt32.init)
            case 3 where entry.name(at: 10) == "Exif":
                entry.integer(UInt32.self, at: 4, .big)
            default: nil
        }
    }

    /// The bytes of an item, of which only the parts that the parser asks for are read
    private static func content(
        _ extents: ItemExtents, file: ByteSection, data: ByteSection?
    ) -> Result<ByteSection, MediaTagsError> {
        let source: ByteSection? =
            switch extents.source {
                case .file: file
                case .data: data
            }
        guard let source, let first = extents.pieces.first else {
            return .failure(.damaged)
        }
        // The length of a single piece can be zero, for everything after the offset
        guard extents.pieces.count > 1 || first.length > 0 else {
            return source.section(from: first.offset)
        }
        return extents.pieces
            .traverse { source.section(at: $0.offset, count: $0.length) }
            .map(ByteSection.init(joining:))
    }

    /// An EXIF item starts with how many bytes to skip after that number
    private static func block(_ item: ByteSection) -> Result<ByteSection, MediaTagsError> {
        item.integer(UInt32.self, at: 0, .big)
            .bind { _ in item.section(from: 4) }
            .flatMap { skipped, rest in rest.section(from: Int(skipped)) }
    }
}
