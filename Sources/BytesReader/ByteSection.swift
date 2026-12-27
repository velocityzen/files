import Foundation

/// A part of a file, such as one chunk.
///
/// Offsets count from the start of the section. A read outside the section fails, so a parser
/// cannot leave the part that it works on. All sections of a file share the read limit of its
/// ``ByteReader``.
@usableFromInline
package struct ByteSection {
    private let reader: ByteReader
    /// The offset of the section in the file.
    private let start: Int
    /// The size of the section, in bytes.
    package let size: Int

    /// Creates a section that covers the whole file.
    @usableFromInline
    package init(_ reader: ByteReader) {
        self.init(reader: reader, start: 0, size: reader.size)
    }

    private init(reader: ByteReader, start: Int, size: Int) {
        self.reader = reader
        self.start = start
        self.size = size
    }

    /// Reads exactly `count` bytes, starting at `offset`.
    ///
    /// - Returns: The bytes, or ``MediaTagsError/damaged`` if the range is not inside the section.
    @usableFromInline
    package func read(at offset: Int, count: Int) -> Result<Data, MediaTagsError> {
        // The sum of the offset and the count can overflow, so compare without it
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            return .failure(.damaged)
        }
        return reader.read(at: start + offset, count: count)
    }

    /// Reads up to `count` bytes, starting at `offset`. Returns fewer if the section ends first.
    @usableFromInline
    package func read(at offset: Int, upTo count: Int) -> Result<Data, MediaTagsError> {
        read(at: offset, count: min(count, max(0, size - offset)))
    }

    /// Reads up to `count` bytes that the parser goes through once and does not keep.
    ///
    /// This costs less than a normal read, so a parser can go through a large part of a file.
    package func scan(at offset: Int, upTo count: Int) -> Result<Data, MediaTagsError> {
        section(from: offset).flatMap { rest in
            reader.read(at: start + offset, count: min(count, rest.size), isScan: true)
        }
    }

    /// Decodes a value from up to `count` bytes, starting at `offset`.
    ///
    /// This is faster than a read if the value does not keep the bytes. The span has fewer bytes
    /// if the section ends first.
    @inlinable
    package func decode<Value>(
        at offset: Int, upTo count: Int, _ body: (RawSpan) -> Value
    ) -> Result<Value, MediaTagsError> {
        switch read(at: offset, upTo: count) {
            case .success(let bytes): .success(body(bytes.bytes))
            case .failure(let error): .failure(error)
        }
    }

    /// Reads the whole section.
    package func readAll() -> Result<Data, MediaTagsError> {
        read(at: 0, count: size)
    }

    /// Reads the whole section into memory, and returns it as a section of its own.
    ///
    /// Use this for a small part with many values. The reads of the new section count against the
    /// limit of the file, so a file cannot make its parser go through the same part again and
    /// again.
    package func loaded() -> Result<ByteSection, MediaTagsError> {
        readAll().map { ByteSection(reader.reader(of: $0)) }
    }

    /// Reads one unsigned integer.
    ///
    /// To read several integers that are side by side, read their bytes once and use
    /// `Data.integer(_:at:_:)`. One read costs less than many.
    ///
    /// - Parameters:
    ///   - type: The type of the integer, which also gives its width.
    ///   - offset: The offset of the first byte.
    ///   - order: The order of the bytes.
    @inlinable
    package func integer<Value: FixedWidthInteger & UnsignedInteger & BitwiseCopyable>(
        _ type: Value.Type, at offset: Int, _ order: ByteOrder
    ) -> Result<Value, MediaTagsError> {
        // A switch, because the compiler does not specialize `flatMap` here
        switch read(at: offset, count: Value.bitWidth / 8) {
            case .failure(let error): return .failure(error)
            case .success(let bytes):
                guard let value = bytes.integer(type, at: 0, order) else {
                    return .failure(.damaged)
                }
                return .success(value)
        }
    }

    /// Returns the part of this section that has `count` bytes and starts at `offset`.
    ///
    /// This reads nothing from the file.
    ///
    /// - Returns: The part, or ``MediaTagsError/damaged`` if it is not inside this section.
    package func section(at offset: Int, count: Int) -> Result<ByteSection, MediaTagsError> {
        // The sum of the offset and the count can overflow, so compare without it
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            return .failure(.damaged)
        }
        return .success(ByteSection(reader: reader, start: start + offset, size: count))
    }

    /// Returns the part of this section from `offset` to the end.
    package func section(from offset: Int) -> Result<ByteSection, MediaTagsError> {
        section(at: offset, count: max(0, size - offset))
    }
}
