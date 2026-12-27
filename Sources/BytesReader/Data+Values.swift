import Foundation

/// The order of the bytes in an integer.
@usableFromInline
package enum ByteOrder: Sendable {
    /// The most significant byte comes first.
    case big
    /// The least significant byte comes first.
    case little
}

/// An encoding of the text in media files.
package enum TextEncoding: Sendable, Equatable {
    case utf8
    /// ISO 8859-1, in which each byte is one character.
    case latin1
    /// The encoding of old QuickTime files.
    case macRoman
    case utf16(ByteOrder)
}

extension RawSpan {
    /// Returns the unsigned integer at `offset`, or `nil` if a part of it is missing.
    ///
    /// - Parameters:
    ///   - type: The type of the integer, which also gives its width.
    ///   - offset: The offset of the first byte.
    ///   - order: The order of the bytes.
    @inlinable
    package func integer<Value: FixedWidthInteger & UnsignedInteger & BitwiseCopyable>(
        _ type: Value.Type, at offset: Int, _ order: ByteOrder
    ) -> Value? {
        guard offset >= 0, offset <= byteCount, Value.bitWidth / 8 <= byteCount - offset else {
            return nil
        }
        let value = unsafeLoadUnaligned(fromUncheckedByteOffset: offset, as: Value.self)
        return switch order {
            case .big: Value(bigEndian: value)
            case .little: Value(littleEndian: value)
        }
    }
}

// These functions read values from the bytes of a file. An offset always counts from the first
// byte, also in a slice of `Data`, whose indices do not start at zero. The result is `nil` if a
// part of the value is missing.
extension Data {
    /// Returns exactly `count` bytes, starting at `offset`.
    package func bytes(at offset: Int, count: Int) -> Data? {
        // The sum of the offset and the count can overflow, so compare without it
        guard offset >= 0, count >= 0, offset <= self.count, count <= self.count - offset else {
            return nil
        }
        let start = startIndex + offset
        return self[start..<start + count]
    }

    /// Returns the unsigned integer at `offset`.
    ///
    /// - Parameters:
    ///   - type: The type of the integer, which also gives its width.
    ///   - offset: The offset of the first byte.
    ///   - order: The order of the bytes.
    @inlinable
    package func integer<Value: FixedWidthInteger & UnsignedInteger & BitwiseCopyable>(
        _ type: Value.Type, at offset: Int, _ order: ByteOrder
    ) -> Value? {
        bytes.integer(type, at: offset, order)
    }

    /// All bytes as one unsigned big-endian integer.
    ///
    /// The value is `nil` if there are no bytes, or if the number is too large for `Int`.
    package var number: Int? {
        guard (1...8).contains(count) else {
            return nil
        }
        return Int(exactly: reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }

    /// Decodes the bytes as text.
    ///
    /// The text ends at the first NUL character, because formats use NUL to fill fields of a fixed
    /// size. White space and line breaks at both ends are removed.
    ///
    /// - Parameter encoding: The encoding of the bytes.
    /// - Returns: The text, or `nil` if it is empty or not valid in the encoding.
    package func text(_ encoding: TextEncoding) -> String? {
        let decoded: String? = withUnsafeBytes { bytes in
            switch encoding {
                case .utf8: String(utf8: bytes.upToNUL)
                case .latin1: String(latin1: bytes.upToNUL)
                case .macRoman: String(bytes: bytes.upToNUL, encoding: .macOSRoman)
                case .utf16(let order): String(utf16: bytes, order)
            }
        }
        return decoded.map(\.trimmed).flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension UnsafeRawBufferPointer {
    /// Returns the offset of the first byte with a value, at `start` or after it.
    ///
    /// The system function compares many bytes at once, and `firstIndex(of:)` only one.
    package func offset(of byte: UInt8, from start: Int = 0) -> Int? {
        guard let first = baseAddress, start < count,
            let found = memchr(first + start, Int32(byte), count - start)
        else {
            return nil
        }
        return UnsafeRawPointer(found) - first
    }

    /// The bytes before the first byte that is zero.
    fileprivate var upToNUL: UnsafeRawBufferPointer {
        UnsafeRawBufferPointer(rebasing: self[..<(offset(of: 0) ?? count)])
    }
}

extension String {
    /// Creates a string from bytes in UTF-8, or returns `nil` if they are not valid.
    fileprivate init?(utf8 bytes: UnsafeRawBufferPointer) {
        // This is several times faster than `String(validating:as:)`
        let units = bytes.bindMemory(to: UInt8.self).span
        guard let text = try? String(copying: UTF8Span(validating: units)) else {
            return nil
        }
        self = text
    }

    /// Creates a string from bytes in Latin-1, where each byte is one character.
    init(latin1 bytes: UnsafeRawBufferPointer) {
        // One character takes at most two bytes in UTF-8
        self.init(unsafeUninitializedCapacity: bytes.count * 2) { buffer in
            var count = 0
            for byte in bytes {
                if byte < 0x80 {
                    buffer[count] = byte
                    count += 1
                } else {
                    buffer[count] = 0xC0 | byte >> 6
                    buffer[count + 1] = 0x80 | byte & 0x3F
                    count += 2
                }
            }
            return count
        }
    }

    /// Creates a string from the bytes in UTF-16 before the first NUL character.
    ///
    /// Only an offset that is a multiple of two can be a NUL. Two zero bytes at another offset
    /// belong to two different characters.
    ///
    /// - Returns: The string, or `nil` if the bytes are not valid UTF-16.
    fileprivate init?(utf16 bytes: UnsafeRawBufferPointer, _ order: ByteOrder) {
        var units = UTF16Units(bytes: bytes, order: order)
        // One unit takes at most three bytes in UTF-8
        self.init(unsafeUninitializedCapacity: bytes.count / 2 * 3) { buffer in
            var count = 0
            while let scalar = units.nextScalar() {
                // Most characters take one byte, and this does not make a collection for them
                if scalar.isASCII {
                    buffer[count] = UInt8(scalar.value)
                    count += 1
                } else {
                    for byte in scalar.utf8 {
                        buffer[count] = byte
                        count += 1
                    }
                }
            }
            return count
        }
        guard units.isValid else {
            return nil
        }
    }

    /// The string without the white space and line breaks at both ends.
    fileprivate var trimmed: String {
        // Most texts start and end with a visible ASCII character, so there is nothing to remove
        let isVisible = { (unit: UInt8?) in unit.map((0x21...0x7E).contains) == true }
        return isVisible(utf8.first) && isVisible(utf8.last)
            ? self : trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Reads the characters in bytes of UTF-16, one after another.
private struct UTF16Units {
    private let bytes: UnsafeRawBufferPointer
    private let order: ByteOrder
    private var offset = 0
    /// Is `false` after a character of which a part is missing.
    private(set) var isValid = true

    init(bytes: UnsafeRawBufferPointer, order: ByteOrder) {
        self.bytes = bytes
        self.order = order
    }

    /// Returns the next character, or `nil` at a NUL, at the end, or if it is not valid.
    mutating func nextScalar() -> Unicode.Scalar? {
        guard offset < bytes.count else {
            return nil
        }
        guard let unit = nextUnit(), let scalar = scalar(from: unit) else {
            isValid = false
            return nil
        }
        return scalar == "\0" ? nil : scalar
    }

    /// Returns the character that starts with a unit. A large character has a second unit.
    private mutating func scalar(from unit: UInt16) -> Unicode.Scalar? {
        guard UTF16.isLeadSurrogate(unit) else {
            return Unicode.Scalar(unit)
        }
        guard let trail = nextUnit(), UTF16.isTrailSurrogate(trail) else {
            return nil
        }
        return UTF16.decode(UTF16.EncodedScalar([unit, trail]))
    }

    private mutating func nextUnit() -> UInt16? {
        guard bytes.count - offset >= 2 else {
            return nil
        }
        defer { offset += 2 }
        let unit = bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self)
        return switch order {
            case .big: UInt16(bigEndian: unit)
            case .little: UInt16(littleEndian: unit)
        }
    }
}
