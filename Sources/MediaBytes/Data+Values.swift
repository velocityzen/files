import Foundation

package enum ByteOrder: Sendable {
    case big
    case little
}

package enum TextEncoding: Sendable, Equatable {
    case utf8
    case latin1
    /// Of old QuickTime files
    case macRoman
    case utf16(ByteOrder)
}

/// Values in the bytes of a file. Offsets count from the first byte, also in a slice, whose
/// indices start elsewhere. A value that is not all there is nil.
extension Data {
    /// Exactly `count` bytes from `offset`
    package func bytes(at offset: Int, count: Int) -> Data? {
        // Compared without adding the two, which could overflow
        guard offset >= 0, count >= 0, offset <= self.count, count <= self.count - offset else {
            return nil
        }
        let start = startIndex + offset
        return self[start..<start + count]
    }

    /// An integer as wide as its type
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

    /// All the bytes as one whole number, the most significant first. Nil for no bytes, and for
    /// a number that takes more than 63 bits.
    package var number: Int? {
        guard (1...8).contains(count) else {
            return nil
        }
        return Int(exactly: reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }

    /// The bytes as text up to the first NUL, which fields of a fixed size are filled up with,
    /// without spaces and line breaks around it. Text that is empty then, or that is not valid
    /// in its encoding, is nil.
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

    /// The bytes before the first character of `width` zero bytes. A character starts at a
    /// multiple of its width, so two zero bytes that belong to two characters don't count.
    private func upToNUL(width: Int) -> Data {
        let end = stride(from: 0, through: count - width, by: width).first { offset in
            self[startIndex + offset..<startIndex + offset + width].allSatisfy { $0 == 0 }
        }
        return prefix(end ?? count)
    }

    /// The bytes in pairs, or nil when one is left over
    private func utf16Units(_ order: ByteOrder) -> [UInt16]? {
        guard count.isMultiple(of: 2) else {
            return nil
        }
        return stride(from: 0, to: count, by: 2).compactMap { integer(UInt16.self, at: $0, order) }
    }
}
