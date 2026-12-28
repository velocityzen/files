import Bytes
import FP
import FPBracket
import FileType
import Foundation

/// A file format that a tag library can read.
///
/// The FileType package finds the type of a file from its content, not from its extension. Some
/// programs export HEIC files with the extension `.jpg`, and those files are read correctly.
@usableFromInline
package struct TagFormat<Tags: Sendable>: Sendable {
    /// The types of the files that have this format.
    @usableFromInline
    package let types: Set<FileTypeExtension>
    /// Reads the tags of a file that has this format, or returns `nil` if the library cannot read
    /// what the file contains.
    @usableFromInline
    package let read: @Sendable (ByteSection) -> Result<Tags?, ByteReaderError>

    /// Creates a format.
    ///
    /// - Parameters:
    ///   - types: The types of the files that have this format.
    ///   - read: Reads the tags of a file that has this format.
    package init(
        types: Set<FileTypeExtension>,
        read: @escaping @Sendable (ByteSection) -> Result<Tags, ByteReaderError>
    ) {
        self.init(types: types, readIfSupported: { file in read(file).map { tags in tags } })
    }

    /// Creates a format that can also contain what the library cannot read.
    ///
    /// - Parameters:
    ///   - types: The types of the files that have this format.
    ///   - read: Reads the tags of a file that has this format, or returns `nil` if the library
    ///     cannot read what the file contains.
    package init(
        types: Set<FileTypeExtension>,
        readIfSupported read: @escaping @Sendable (ByteSection) -> Result<Tags?, ByteReaderError>
    ) {
        self.types = types
        self.read = read
    }
}

/// Returns the usual extensions of the files that have one of the formats, in lowercase and without
/// the dot.
///
/// Several types can have the same extension. FileType gives the most usual type first, and only that
/// one counts. For example, an `asf` file can be music, but the extension does not show it.
///
/// - Parameters:
///   - formats: The formats that the library can read.
///   - group: The group of the files that are of interest. Music and videos can have the same formats.
package func fileExtensions<Tags>(
    of formats: [TagFormat<Tags>], in group: FileTypeMIMEGroup
) -> Set<String> {
    let types = formats.reduce(into: Set<FileTypeExtension>()) { $0.formUnion($1.types) }
    return Set(types.flatMap(\.fileExtensions)).filter { name in
        FileType.all(forFileExtension: name).first.map {
            types.contains($0.type) && $0.mimeGroup == group
        } == true
    }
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
    return format.read(ByteSection(reader))
        .mapError(MediaTagsError.init)
        .flatMap { tags in .fromOptional(tags, error: .unsupportedFormat) }
}
