import Bytes
import FPBracket
import FileType
import Foundation

/// A file format that a tag library can read.
///
/// The FileType package finds the type of a file from its content, not from its extension. Some
/// programs export HEIC files with the extension `.jpg`, and those files are read correctly. The
/// extensions only say which files are of interest to the library.
@usableFromInline
package struct TagFormat<Tags: Sendable>: Sendable {
    /// The types of the files that have this format.
    @usableFromInline
    package let types: Set<FileTypeExtension>
    /// The usual extensions of the format, in lowercase and without the dot.
    package let fileExtensions: Set<String>
    /// Reads the tags of a file that has this format.
    @usableFromInline
    package let read: @Sendable (ByteSection) -> Result<Tags, ByteReaderError>

    /// Creates a format.
    ///
    /// - Parameters:
    ///   - types: The types of the files that have this format.
    ///   - fileExtensions: The usual extensions, in lowercase and without the dot.
    ///   - read: Reads the tags of a file that has this format.
    package init(
        types: Set<FileTypeExtension>,
        fileExtensions: Set<String>,
        read: @escaping @Sendable (ByteSection) -> Result<Tags, ByteReaderError>
    ) {
        self.types = types
        self.fileExtensions = fileExtensions
        self.read = read
    }
}

/// Returns the extensions of all the formats.
package func fileExtensions<Tags>(of formats: [TagFormat<Tags>]) -> Set<String> {
    formats.reduce(into: []) { $0.formUnion($1.fileExtensions) }
}

/// Reads the tags of the file at a path.
///
/// - Parameters:
///   - path: The path of the file.
///   - formats: The formats that the library can read.
///   - limit: The total cost of the reads of the tags, in bytes. See `ByteReader`. The reads that
///     find the type of the file do not count.
/// - Returns: The tags, or ``MediaTagsError/unsupportedFormat`` if the file has none of the formats.
@inlinable
package func readTags<Tags>(
    at path: String, in formats: [TagFormat<Tags>], limit: Int = ByteReader.defaultLimit
) -> Result<Tags, MediaTagsError> {
    let withFile = openFile(at: path)
    return withFile { file in
        FileType.read(from: file)
            .mapError(MediaTagsError.init)
            .flatMap { type in
                ByteReader.file(descriptor: file.fileDescriptor, limit: limit)
                    .mapError(MediaTagsError.init)
                    .flatMap { reader in readTags(from: reader, type: type?.type, in: formats) }
            }
    }
}

/// Reads the tags of a file that is in memory.
///
/// - Parameters:
///   - data: The bytes of the file.
///   - formats: The formats that the library can read.
///   - limit: The total cost of the reads of the tags, in bytes.
/// - Returns: The tags, or ``MediaTagsError/unsupportedFormat`` if the file has none of the formats.
package func readTags<Tags>(
    in data: Data, formats: [TagFormat<Tags>], limit: Int = ByteReader.defaultLimit
) -> Result<Tags, MediaTagsError> {
    readTags(
        from: ByteReader(data, limit: limit), type: FileType.detect(in: data)?.type, in: formats)
}

/// Reads the tags of a file whose type is known.
///
/// - Parameters:
///   - reader: The reader of the file.
///   - type: The type of the file, or `nil` if it is not known.
///   - formats: The formats that the library can read.
/// - Returns: The tags, or ``MediaTagsError/unsupportedFormat`` if the file has none of the formats.
@inlinable
package func readTags<Tags>(
    from reader: ByteReader, type: FileTypeExtension?, in formats: [TagFormat<Tags>]
) -> Result<Tags, MediaTagsError> {
    guard let type, let format = formats.first(where: { $0.types.contains(type) }) else {
        return .failure(.unsupportedFormat)
    }
    return format.read(ByteSection(reader)).mapError(MediaTagsError.init)
}
