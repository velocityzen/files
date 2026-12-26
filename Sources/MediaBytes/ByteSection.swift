import FP
import Foundation

/// A part of a file, such as one chunk. Its offsets count from its own start, and nothing
/// outside it can be read. Reads share the limit of the file's reader.
package struct ByteSection {
    private let reader: ByteReader
    private let start: Int
    package let size: Int

    /// The whole file
    package init(_ reader: ByteReader) {
        self.init(reader: reader, start: 0, size: reader.size)
    }

    private init(reader: ByteReader, start: Int, size: Int) {
        self.reader = reader
        self.start = start
        self.size = size
    }

    /// Exactly `count` bytes from `offset`
    package func read(at offset: Int, count: Int) -> Result<Data, MediaTagsError> {
        section(at: offset, count: count).flatMap { reader.read(at: $0.start, count: count) }
    }

    /// Up to `count` bytes from `offset`, fewer where the section ends
    package func read(at offset: Int, upTo count: Int) -> Result<Data, MediaTagsError> {
        read(at: offset, count: min(count, max(0, size - offset)))
    }

    /// Every byte
    package func readAll() -> Result<Data, MediaTagsError> {
        read(at: 0, count: size)
    }

    /// One integer. Several that are side by side cost less as one read.
    package func integer<Value: FixedWidthInteger & UnsignedInteger>(
        _ type: Value.Type, at offset: Int, _ order: ByteOrder
    ) -> Result<Value, MediaTagsError> {
        read(at: offset, count: Value.bitWidth / 8)
            .flatMap { .fromOptional($0.integer(type, at: 0, order), error: .damaged) }
    }

    package func section(at offset: Int, count: Int) -> Result<ByteSection, MediaTagsError> {
        // Compared without adding the two, which could overflow
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            return .failure(.damaged)
        }
        return .success(ByteSection(reader: reader, start: start + offset, size: count))
    }

    /// Everything from `offset` to the end
    package func section(from offset: Int) -> Result<ByteSection, MediaTagsError> {
        section(at: offset, count: max(0, size - offset))
    }
}
