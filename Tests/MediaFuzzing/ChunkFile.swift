/// The chunks of RIFF files, such as WAV and AVI, and of AIFF
package enum ChunkFile {
    package static func chunk(
        _ name: String, _ content: [UInt8], isBig: Bool = false
    ) -> [UInt8] {
        Array(name.utf8) + (isBig ? big(content.count, 4) : little(content.count, 4)) + content
            + [UInt8](repeating: 0, count: content.count % 2)
    }

    package static func riff(_ type: String, _ chunks: [(String, [UInt8])]) -> [UInt8] {
        chunk("RIFF", Array(type.utf8) + chunks.flatMap { chunk($0, $1) })
    }

    package static func aiff(_ chunks: [(String, [UInt8])]) -> [UInt8] {
        chunk(
            "FORM", Array("AIFF".utf8) + chunks.flatMap { chunk($0, $1, isBig: true) },
            isBig: true)
    }

    /// The content of a `LIST` chunk
    package static func list(_ type: String, _ chunks: [(String, [UInt8])]) -> [UInt8] {
        Array(type.utf8) + chunks.flatMap { chunk($0, $1) }
    }
}
