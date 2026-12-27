extension RawSpan {
    /// Returns the byte at `offset`, or `nil` if the span ends before it.
    package func byte(at offset: Int) -> UInt8? {
        byteOffsets.contains(offset) ? self[offset] : nil
    }

    /// Returns `true` if the first bytes of the span are equal to `prefix`.
    package func starts(with prefix: [UInt8]) -> Bool {
        prefix.count <= byteCount && prefix.indices.allSatisfy { self[$0] == prefix[$0] }
    }

    /// A Boolean value that indicates whether all bytes are zero. It is `true` for an empty span.
    package var isZero: Bool {
        byteOffsets.allSatisfy { self[$0] == 0 }
    }
}

extension [UInt8] {
    /// Creates an array with a copy of the bytes.
    package init(_ bytes: RawSpan) {
        self = bytes.withUnsafeBytes { [UInt8]($0) }
    }
}
