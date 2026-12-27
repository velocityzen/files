import FP
import Foundation

extension [Chunk] {
    /// Returns the chunks in the first RIFF list of a type.
    ///
    /// RIFF files keep related values in a chunk with the name `LIST`. The first four characters
    /// of its content are the type of the list, such as `INFO`.
    ///
    /// - Parameter type: The four characters of the type.
    /// - Returns: The chunks in the list, or `nil` if there is no list of this type.
    package func list(_ type: ChunkName) -> Result<[Chunk]?, MediaTagsError> {
        filter { $0.name == "LIST" }
            .firstValue { list in
                list.content.read(at: 0, upTo: 4).map { $0.name(at: 0) == type ? list : nil }
            }
            .mapFound { list in list.content.chunks(.riff, from: 4) }
    }

    /// Returns the text of the first chunk that has the name and is not empty.
    ///
    /// RIFF does not specify an encoding. This tries UTF-8 first, because text in another encoding
    /// is almost never valid UTF-8. If that fails, it uses Latin-1.
    ///
    /// - Parameter name: The four characters that name the chunk.
    /// - Returns: The text, or `nil` if no such chunk has text.
    package func text(of name: ChunkName) -> Result<String?, MediaTagsError> {
        firstValue { chunk in
            chunk.name == name
                ? chunk.content.readAll().map { $0.text(.utf8) ?? $0.text(.latin1) }
                : .success(nil)
        }
    }
}
