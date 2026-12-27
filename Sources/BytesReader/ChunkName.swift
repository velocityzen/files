/// The four bytes that name a chunk, such as `moov`.
///
/// The bytes are kept as one integer. So a comparison of two names is one instruction, and a name
/// takes no memory of its own.
@usableFromInline
package struct ChunkName: Hashable, Sendable {
    /// The four bytes, as a big-endian integer.
    @usableFromInline
    package let code: UInt32

    @inlinable
    package init(code: UInt32) {
        self.code = code
    }

    /// Creates a name from a text, or `nil` if the text does not have four Latin-1 characters.
    package init?(_ text: String) {
        let scalars = text.unicodeScalars
        guard scalars.count == 4, scalars.allSatisfy({ $0.value < 0x100 }) else {
            return nil
        }
        self.init(code: scalars.reduce(0) { $0 << 8 | $1.value })
    }

    /// A Boolean value that indicates whether all bytes are visible ASCII characters or spaces, as
    /// in the names of all RIFF chunks.
    var isASCII: Bool {
        withUnsafeBytes(of: code) { $0.allSatisfy { (0x20...0x7E).contains($0) } }
    }

    /// The name as text. Each byte is one Latin-1 character, because some names start with `©`.
    package var text: String {
        withUnsafeBytes(of: code.bigEndian) { String(latin1: $0) }
    }
}

extension ChunkName: ExpressibleByStringLiteral {
    /// Creates a name from four Latin-1 characters.
    @inlinable
    package init(stringLiteral name: StaticString) {
        if name.hasPointerRepresentation, name.utf8CodeUnitCount == 4 {
            let bytes = UnsafeRawPointer(name.utf8Start)
            self.init(code: UInt32(bigEndian: bytes.loadUnaligned(as: UInt32.self)))
        } else {
            let scalars = name.withUTF8Buffer { String(decoding: $0, as: UTF8.self) }.unicodeScalars
            precondition(
                scalars.count == 4 && scalars.allSatisfy { $0.value < 0x100 },
                "the name of a chunk has four Latin-1 characters")
            self.init(code: scalars.reduce(0) { $0 << 8 | $1.value })
        }
    }
}

extension ChunkName: CustomStringConvertible {
    @usableFromInline
    package var description: String { text }
}
