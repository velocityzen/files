import FP
import FPBracket
import Foundation

/// Reads and writes the tags of FLAC files.
enum FLACTags {
    /// The size of the padding in a file that is written again, in bytes.
    ///
    /// Later changes to the tags can use this space, so the file does not have to be written again.
    static let rewritePadding = 8 * 1024

    /// Reads the tags of a FLAC file.
    static func read(at path: String) -> Result<VorbisComments, FLACTagsError> {
        metadata(of: path).flatMap { $0.comments(path: path) }
    }

    /// Replaces all tags of a FLAC file. The name of the encoder does not change.
    ///
    /// If the new metadata fits in the place of the old metadata and its padding, only that part of
    /// the file changes. If it does not fit, a new file with more padding replaces the old one.
    ///
    /// - Parameters:
    ///   - fields: The names and values of the tags.
    ///   - path: The path of the file.
    static func write(_ fields: [(key: String, value: String)], to path: String) -> Result<
        Void, FLACTagsError
    > {
        metadata(of: path)
            .map { $0.replacingComments(with: fields) }
            .flatMap { metadata in
                guard let fitted = metadata.fitted(to: metadata.audioOffset) else {
                    return rewrite(path, with: metadata.padded(by: rewritePadding))
                }
                return fitted.encodedHeader(path: path).flatMap { writeInPlace($0, to: path) }
            }
    }

    /// Reads the metadata of a file.
    ///
    /// This does not map the file into memory. The file changes next, and a process can crash if a
    /// file that it mapped changes.
    private static func metadata(of path: String) -> Result<FLACMetadata, FLACTagsError> {
        let withFile = openForReading(path).mapError(FLACTagsError.fileSystem)
        return withFile { FLACMetadata.read(from: $0, path: path) }
    }

    /// Writes the metadata over the start of a file.
    private static func writeInPlace(_ header: Data, to path: String) -> Result<
        Void, FLACTagsError
    > {
        let withFile = openForUpdating(path)
        return withFile { $0.writeChunk(header) }.mapError(FLACTagsError.fileSystem)
    }

    /// Writes the new metadata and the old audio to a temporary file, which then replaces the old
    /// file.
    private static func rewrite(_ path: String, with metadata: FLACMetadata) -> Result<
        Void, FLACTagsError
    > {
        let withTemporaryFile = temporaryFile(nextTo: path)
        return metadata.encodedHeader(path: path).flatMap { header in
            withTemporaryFile { temporary in
                let files = openForReading(path).flatMap { input in
                    createForWriting(temporary).map { output in (input, output) }
                }
                return files { input, output in
                    input.seek(to: metadata.audioOffset)
                        .flatMap { _ in output.writeChunk(header) }
                        .flatMap { _ in copyContents(from: input, to: output) }
                }
                .flatMap { _ in
                    // The file can itself be a temporary file, such as a new track of an album
                    OngoingWork.shared.creating { renameItem(at: temporary, to: path) }
                }
            }
            .mapError(FLACTagsError.fileSystem)
        }
    }
}
