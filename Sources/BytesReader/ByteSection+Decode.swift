import Bytes

extension ByteSection {
    /// Reads the whole section and decodes a value from its bytes.
    package func decode<Value>(
        _ body: (_ bytes: RawSpan) -> Value
    ) -> Result<Value, ByteReaderError> {
        decode(at: 0, upTo: size, body)
    }
}
