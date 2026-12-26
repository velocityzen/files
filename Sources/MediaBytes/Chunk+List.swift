import FP
import Foundation

extension [Chunk] {
    /// The chunks in the first `LIST` of this type, or nil if there is none. RIFF files keep
    /// values in lists, such as `INFO`.
    package func list(_ type: String) -> Result<[Chunk]?, MediaTagsError> {
        filter { $0.name == "LIST" }
            .firstValue { list in
                list.content.read(at: 0, upTo: 4).map { $0.name(at: 0) == type ? list : nil }
            }
            .mapFound { list in list.content.chunks(.riff, from: 4) }
    }

    /// The text of the first chunk with this name. The format says nothing about the encoding,
    /// and text that is valid as UTF-8 almost never is anything else.
    package func text(of name: String) -> Result<String?, MediaTagsError> {
        firstValue { chunk in
            chunk.name == name
                ? chunk.content.readAll().map { $0.text(.utf8) ?? $0.text(.latin1) }
                : .success(nil)
        }
    }
}
