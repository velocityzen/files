import Foundation
import MediaBytes

/// HEIC and AVIF files hold numbered items, such as the image, its preview and the EXIF block.
/// One list names them and another says where they are.
enum HEIF {
    static func exif(in file: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        file.chunk("meta", .iso).flatMap { meta in
            // A version comes before the first box in `meta`
            meta.map { $0.chunks(.iso, from: 4) } ?? .success([])
        }
        .flatMap { boxes in
            let named = Dictionary(
                boxes.map { ($0.name, $0.content) }, uniquingKeysWith: { first, _ in first })
            guard let items = named["iinf"], let locations = named["iloc"] else {
                return .success(nil)
            }
            return exifItem(in: items).flatMap { item in
                guard let item else {
                    return .success(nil)
                }
                return locations.readAll().flatMap { bytes in
                    guard let extents = ItemExtents(of: item, in: bytes) else {
                        return .failure(.damaged)
                    }
                    return content(extents, file: file, data: named["idat"]).flatMap(block)
                }
            }
        }
    }

    /// The number of the item that holds EXIF
    private static func exifItem(in list: ByteSection) -> Result<UInt32?, MediaTagsError> {
        list.read(at: 0, upTo: 8).flatMap { header in
            // The count of items after the version is as wide as the version says
            list.chunks(.iso, from: header.first == 0 ? 6 : 8)
        }
        .flatMap { entries in
            for entry in entries where entry.name == "infe" {
                switch entry.content.read(at: 0, upTo: 14) {
                    case .failure(let error): return .failure(error)
                    case .success(let bytes):
                        // The number, two bytes of protection, and the type. Older versions
                        // have no type.
                        let item: UInt32? =
                            switch bytes.first {
                                case 2 where bytes.name(at: 8) == "Exif":
                                    bytes.integer(UInt16.self, at: 4, .big).map(UInt32.init)
                                case 3 where bytes.name(at: 10) == "Exif":
                                    bytes.integer(UInt32.self, at: 4, .big)
                                default: nil
                            }
                        if let item { return .success(item) }
                }
            }
            return .success(nil)
        }
    }

    /// The bytes of an item. Almost always they are in one piece, and then only the parts that
    /// the parser asks for are read.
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
        guard extents.pieces.count > 1 else {
            // A length of zero is everything after the offset
            return first.length == 0
                ? source.section(from: first.offset)
                : source.section(at: first.offset, count: first.length)
        }
        var bytes = Data()
        for piece in extents.pieces {
            switch source.read(at: piece.offset, count: piece.length) {
                case .failure(let error): return .failure(error)
                case .success(let piece): bytes += piece
            }
        }
        return .success(ByteSection(ByteReader(bytes)))
    }

    /// An EXIF item starts with how many bytes to skip after that number
    private static func block(_ item: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        item.read(at: 0, count: 4).flatMap { bytes in
            let skipped = bytes.integer(UInt32.self, at: 0, .big).map(Int.init) ?? 0
            return item.section(from: 4).flatMap { $0.section(from: skipped) }
                .map(Optional.some)
        }
    }
}

/// Where the bytes of one item are
struct ItemExtents: Equatable {
    enum Source {
        /// Offsets count from the start of the file
        case file
        /// They count from the start of the `idat` box
        case data
    }

    struct Piece: Equatable {
        let offset: Int
        let length: Int
    }

    let source: Source
    let pieces: [Piece]

    /// Reads the content of an `iloc` box up to the item. Nil if the item is not in it, if the
    /// box ends too early, or if it keeps the item in another file.
    init?(of item: UInt32, in bytes: Data) {
        var fields = BigEndianFields(bytes)
        guard let version = fields.next(bytes: 1), version <= 2, fields.next(bytes: 3) != nil,
            let widths = fields.next(bytes: 2),
            let count = fields.next(bytes: version < 2 ? 2 : 4)
        else {
            return nil
        }
        let width = { (shift: Int) in (widths >> shift) & 0xF }
        let (offset, length, base, index) = (
            width(12), width(8), width(4), version == 0 ? 0 : width(0)
        )
        for _ in 0..<count {
            guard let number = fields.next(bytes: version < 2 ? 2 : 4),
                let method = version == 0 ? 0 : fields.next(bytes: 2),
                let otherFile = fields.next(bytes: 2), let start = fields.next(bytes: base),
                let pieceCount = fields.next(bytes: 2)
            else {
                return nil
            }
            // Pieces that take no bytes could be any number of them, and would cost nothing
            guard pieceCount <= 1 || index + offset + length > 0 else {
                return nil
            }
            var pieces: [Piece] = []
            for _ in 0..<pieceCount {
                guard fields.next(bytes: index) != nil,
                    let pieceOffset = fields.next(bytes: offset),
                    let pieceLength = fields.next(bytes: length)
                else {
                    return nil
                }
                let (place, overflow) = start.addingReportingOverflow(pieceOffset)
                guard !overflow else {
                    return nil
                }
                pieces.append(Piece(offset: place, length: pieceLength))
            }
            if number == Int(item) {
                guard otherFile == 0, let source = Self.source(method) else {
                    return nil
                }
                self.source = source
                self.pieces = pieces
                return
            }
        }
        return nil
    }

    private static func source(_ method: Int) -> Source? {
        switch method & 0xF {
            case 0: .file
            case 1: .data
            // Inside another item, which no EXIF block is
            default: nil
        }
    }
}

/// Big-endian numbers of different widths, one after another
private struct BigEndianFields {
    private var rest: Data

    init(_ bytes: Data) {
        rest = bytes
    }

    /// The next number, 0 for one of no bytes, or nil if it is not all there or has no place in
    /// an `Int`
    mutating func next(bytes width: Int) -> Int? {
        guard width <= 8, let bytes = rest.bytes(at: 0, count: width) else {
            return nil
        }
        rest = rest.dropFirst(width)
        return Int(exactly: bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }
}
