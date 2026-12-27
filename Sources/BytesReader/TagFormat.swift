import Bytes
import FPBracket

/// A file format that a tag library can read.
///
/// The first bytes of a file decide its format, not its extension. Some programs export HEIC
/// files with the extension `.jpg`, and those files are read correctly. The extensions only say
/// which files are of interest to the library.
@usableFromInline
package struct TagFormat<Tags: Sendable>: Sendable {
    /// The number of bytes from the start of a file that ``recognizes`` receives. It receives
    /// fewer bytes if the file is shorter.
    @inlinable
    package static var startLength: Int { 64 }

    /// The usual extensions of the format, in lowercase and without the dot.
    package let fileExtensions: Set<String>
    /// Returns `true` if a file that starts with these bytes has this format.
    @usableFromInline
    package let recognizes: @Sendable (_ start: RawSpan) -> Bool
    /// Reads the tags of a file that has this format.
    @usableFromInline
    package let read: @Sendable (ByteSection) -> Result<Tags, MediaTagsError>

    /// Creates a format.
    ///
    /// - Parameters:
    ///   - fileExtensions: The usual extensions, in lowercase and without the dot.
    ///   - recognizes: Returns `true` if a file that starts with these bytes has this format.
    ///   - read: Reads the tags of a file that has this format.
    package init(
        fileExtensions: Set<String>,
        recognizes: @escaping @Sendable (_ start: RawSpan) -> Bool,
        read: @escaping @Sendable (ByteSection) -> Result<Tags, ByteReaderError>
    ) {
        self.init(
            fileExtensions: fileExtensions, recognizes: recognizes,
            read: { file in read(file).mapError(MediaTagsError.init) })
    }

    /// Creates a format of which some files are not supported.
    ///
    /// The start of such a file does not show this. So `read` can also fail with
    /// ``MediaTagsError/unsupportedFormat``.
    package init(
        fileExtensions: Set<String>,
        recognizes: @escaping @Sendable (_ start: RawSpan) -> Bool,
        read: @escaping @Sendable (ByteSection) -> Result<Tags, MediaTagsError>
    ) {
        self.fileExtensions = fileExtensions
        self.recognizes = recognizes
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
///   - formats: The formats to try. The first one that recognizes the file reads it.
///   - limit: The total cost of the reads that are permitted, in bytes. See `ByteReader`.
/// - Returns: The tags, or ``MediaTagsError/unsupportedFormat`` if no format recognizes the file.
@inlinable
package func readTags<Tags>(
    at path: String, in formats: [TagFormat<Tags>], limit: Int = ByteReader.defaultLimit
) -> Result<Tags, MediaTagsError> {
    let withFile = ByteReader.file(at: path, limit: limit).mapError(MediaTagsError.init)
    return withFile { readTags(from: $0, in: formats) }
}

/// Reads the tags of a file that is already open, or that is in memory.
///
/// - Parameters:
///   - reader: The reader of the file.
///   - formats: The formats to try. The first one that recognizes the file reads it.
/// - Returns: The tags, or ``MediaTagsError/unsupportedFormat`` if no format recognizes the file.
@inlinable
package func readTags<Tags>(
    from reader: ByteReader, in formats: [TagFormat<Tags>]
) -> Result<Tags, MediaTagsError> {
    let file = ByteSection(reader)
    return file.decode(at: 0, upTo: TagFormat<Tags>.startLength) { start in
        formats.first { $0.recognizes(start) }
    }
    .mapError(MediaTagsError.init)
    .flatMap { format in format?.read(file) ?? .failure(.unsupportedFormat) }
}
