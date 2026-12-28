import Bytes
import FP

// Matroska and WebM files are based on EBML, in which each chunk is called an element. The content
// of an element can be a value or a list of other elements.

extension Chunk {
    /// A Boolean value that indicates whether the element continues to the end of its parent,
    /// because its length is not known or too large.
    ///
    /// A program starts a segment or a cluster before it knows the length. If the program is
    /// interrupted, it never writes the correct length, and the file can end early.
    var isOpen: Bool { statedSize != content.size }

    /// Reads the elements in this one.
    ///
    /// This loads the whole content into memory. Use it only for elements that describe the file,
    /// because those are small.
    func children() -> Result<[Chunk], ByteReaderError> {
        content.loaded().flatMap { $0.chunks(layout: .ebml) }
    }
}

extension [Chunk] {
    /// Reads the first element that has an identifier, or returns `nil` if there is none.
    ///
    /// - Parameters:
    ///   - identifier: The identifier of the element.
    ///   - decode: Decodes the value from the content of the element.
    func value<Value>(
        _ identifier: ChunkName, _ decode: (_ bytes: RawSpan) -> Value?
    ) -> Result<Value?, ByteReaderError> {
        Result.success(first { $0.name == identifier })
            .flatMapFound { element in element.content.decode(decode) }
    }

    /// Reads the first element that has an identifier as an integer, or `nil` if there is none.
    func number(_ identifier: ChunkName) -> Result<Int?, ByteReaderError> {
        value(identifier) { $0.integer(at: 0, count: $0.byteCount, order: .bigEndian) }
    }

    /// Reads the first element that has an identifier as text, or `nil` if there is none.
    func text(_ identifier: ChunkName) -> Result<String?, ByteReaderError> {
        value(identifier) { $0.text(encoding: .utf8) }
    }

    /// Reads the children of all elements that have an identifier, in file order.
    func children(of identifier: ChunkName) -> Result<[Chunk], ByteReaderError> {
        filter { $0.name == identifier }
            .traverse { $0.children() }
            .map { $0.flatMap(\.self) }
    }
}
