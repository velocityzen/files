import Foundation

/// A file format that tags are read from. The file extension says which kind of file it is,
/// such as an image. The first bytes say which format, so a HEIC file named `.jpg`, as some
/// exports name it, is read as what it is.
package struct TagFormat<Tags: Sendable>: Sendable {
    /// How many bytes from the start of a file `recognizes` gets, fewer from a shorter file
    package static var startLength: Int { 64 }

    /// In lower case, without the dot
    package let fileExtensions: Set<String>
    package let recognizes: @Sendable (_ start: Data) -> Bool
    package let read: @Sendable (ByteReader) -> Result<Tags, MediaTagsError>

    package init(
        fileExtensions: Set<String>,
        recognizes: @escaping @Sendable (_ start: Data) -> Bool,
        read: @escaping @Sendable (ByteReader) -> Result<Tags, MediaTagsError>
    ) {
        self.fileExtensions = fileExtensions
        self.recognizes = recognizes
        self.read = read
    }
}

/// The extensions of all the formats
package func fileExtensions<Tags>(of formats: [TagFormat<Tags>]) -> Set<String> {
    formats.reduce(into: []) { $0.formUnion($1.fileExtensions) }
}

/// Reads the tags of a file in the first of the formats that recognizes it
package func readTags<Tags>(
    at path: String, in formats: [TagFormat<Tags>], limit: Int = ByteReader.defaultLimit
) -> Result<Tags, MediaTagsError> {
    ByteReader.withFile(at: path, limit: limit) { reader in
        reader.read(at: 0, count: min(reader.size, TagFormat<Tags>.startLength)).flatMap { start in
            formats.first { $0.recognizes(start) }.map { $0.read(reader) }
                ?? .failure(.wrongKind)
        }
    }
}
