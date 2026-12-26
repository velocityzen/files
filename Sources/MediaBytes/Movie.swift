import FP
import Foundation

/// MP4 and QuickTime files, whether they hold sound or pictures too, keep everything that
/// describes them in one box
package enum Movie {
    /// The box, or nil in a file without one. It can come after gigabytes of pictures, which
    /// are stepped over.
    package static func box(in file: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        file.chunk("moov", .iso)
    }

    /// The values with the wanted names in the list that iTunes made common
    package static func items(
        in movie: ByteSection, named wanted: Set<String>
    ) -> Result<[MovieValue], MediaTagsError> {
        movie.chunk("udta", .iso)
            .flatMapFound { $0.chunk("meta", .iso) }
            .flatMapFound(boxes)
            .flatMapFound { $0.chunk("ilst", .iso) }
            .mapFound { list in list.chunks(.iso) }
            .map { items in (items ?? []).filter { wanted.contains($0.name) } }
            .flatMap { items in items.traverse(MovieValue.read) }
            .map { $0.compact() }
    }

    /// The boxes in a `meta` box. MP4 puts a version of four bytes before them, and QuickTime
    /// does not.
    private static func boxes(in metadata: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        metadata.read(at: 0, upTo: 8).flatMap { start in
            metadata.section(from: start.name(at: 4) == "hdlr" ? 0 : 4).map(Optional.some)
        }
    }
}

/// One value of a list in a movie box
package struct MovieValue: Sendable, Equatable {
    package let name: String
    /// How the bytes are to be read, as a number that QuickTime gives to each way
    private let type: UInt32
    package let bytes: Data

    /// The first value of an item, or nil if it has none
    static func read(_ item: Chunk) -> Result<MovieValue?, MediaTagsError> {
        item.content.chunk("data", .iso)
            .mapFound { $0.readAll() }
            .map { data in data.flatMap { MovieValue(name: item.name, data: $0) } }
    }

    /// The type and the language, four bytes each, come before the value
    private init?(name: String, data: Data) {
        guard let type = data.integer(UInt32.self, at: 0, .big), data.count >= 8 else {
            return nil
        }
        self.name = name
        self.type = type
        self.bytes = data.dropFirst(8)
    }

    package var text: String? {
        bytes.text(type == 2 ? .utf16(.big) : .utf8)
    }
}
