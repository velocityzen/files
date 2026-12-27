import Foundation

/// The order of the bytes in an integer.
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
    package func integer<Value: FixedWidthInteger & UnsignedInteger>(
        _ type: Value.Type, at offset: Int, _ order: ByteOrder
    ) -> Value? {
        bytes(at: offset, count: Value.bitWidth / 8).map { bytes in
            let value = bytes.withUnsafeBytes { $0.loadUnaligned(as: Value.self) }
            return switch order {
                case .big: Value(bigEndian: value)
                case .little: Value(littleEndian: value)
            }
        }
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
        let decoded: String? =
            switch encoding {
                case .utf8: String(validating: upToNUL(width: 1), as: UTF8.self)
                case .latin1:
                    String(String.UnicodeScalarView(upToNUL(width: 1).map(Unicode.Scalar.init)))
                case .macRoman: String(data: upToNUL(width: 1), encoding: .macOSRoman)
                case .utf16(let order):
                    upToNUL(width: 2).utf16Units(order).flatMap {
                        String(validating: $0, as: UTF16.self)
                    }
            }
        return decoded.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Returns the bytes before the first NUL character.
    ///
    /// Only offsets that are a multiple of `width` count. In UTF-16, two zero bytes can belong to
    /// two different characters, and then they are no NUL.
    ///
    /// - Parameter width: The number of bytes in one character.
    private func upToNUL(width: Int) -> Data {
        let end = stride(from: 0, through: count - width, by: width).first { offset in
            self[startIndex + offset..<startIndex + offset + width].allSatisfy { $0 == 0 }
        }
        return prefix(end ?? count)
    }

    /// Returns the bytes as UTF-16 code units, or `nil` if the number of bytes is odd.
    private func utf16Units(_ order: ByteOrder) -> [UInt16]? {
        guard count.isMultiple(of: 2) else {
            return nil
        }
        return stride(from: 0, to: count, by: 2).compactMap { integer(UInt16.self, at: $0, order) }
    }
}
