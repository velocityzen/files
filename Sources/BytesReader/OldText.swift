import Bytes

extension RawSpan {
    /// The bytes as text in Latin-1, the encoding of tags from before Unicode.
    ///
    /// Windows programs also write some characters that Latin-1 does not have, such as the
    /// apostrophe in `Don’t` and the euro sign. Latin-1 has only control characters at their places.
    /// If the bytes contain such a character, the encoding is therefore Windows-1252.
    ///
    /// The value is `nil` if there is no text.
    package var latin1OrWindowsText: String? {
        let isWindows = byteOffsets.prefix { self[$0] != 0 }
            .contains { (0x80...0x9F).contains(self[$0]) }
        return (isWindows ? text(encoding: .windowsCP1252) : nil) ?? text(encoding: .isoLatin1)
    }
}

extension [Chunk] {
    /// Reads the text of the first chunk that has a name and is not empty, or `nil` if there is
    /// none.
    ///
    /// The format does not say which encoding the text has. Text in another encoding is almost never
    /// valid UTF-8, so this tries UTF-8 first.
    ///
    /// - Parameters:
    ///   - name: The name of the chunk.
    ///   - decode: Decodes text that is not valid UTF-8.
    package func text(
        of name: ChunkName, orElse decode: (_ bytes: RawSpan) -> String?
    ) -> Result<String?, ByteReaderError> {
        firstValue { chunk in
            chunk.name == name
                ? chunk.content.decode { $0.text(encoding: .utf8) ?? decode($0) }
                : .success(nil)
        }
    }
}
