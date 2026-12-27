import FP
import Foundation

/// The minimum size of a file whose copy reports its progress, in bytes.
///
/// A clone of a file needs almost no time, so it never reports progress.
let minSizeToChunk = copyChunkSize * 10

/// A file to copy.
struct SourceFile {
    /// The path of the file.
    let path: String
    /// The attributes of the file at the start of the copy.
    let attributes: FileAttributes

    /// Reads the attributes of a file.
    static func load(_ path: String) -> Result<SourceFile, FileSystemError> {
        fileAttributes(at: path).map { SourceFile(path: path, attributes: $0) }
    }
}

/// Copies or updates one file, and reports its progress and its result.
///
/// - Returns: `true` if the copy succeeded.
@discardableResult
func copyOperation(
    for operation: FileOperation,
    with continuation: AsyncStream<OperationResult>.Continuation
) -> Bool {
    reportCopy(for: operation, with: continuation) { source, onProgress in
        copyIntoPlace(
            source, to: operation.right,
            replacingFile: operation.type == .update && operation.replacesComparedFile,
            onProgress: onProgress)
    }
}

/// Runs the copy of one file, and reports its progress and its result.
///
/// - Returns: `true` if the copy succeeded.
func reportCopy(
    for operation: FileOperation,
    with continuation: AsyncStream<OperationResult>.Continuation,
    _ copy: (SourceFile, (Int64) -> Void) -> Result<Void, FileSystemError>
) -> Bool {
    guard let left = operation.left else {
        continuation.failure(
            operation: operation,
            error: DirectorySyncError.operationFailed("No left for copy/update operation")
        )
        return false
    }

    return SourceFile.load(left)
        .flatMap { source in
            copy(source) { bytesCopied in
                continuation.success(operation: operation, bytesTransferred: bytesCopied)
            }
            .map { source.attributes.size }
        }
        .match(
            {
                continuation.success(operation: operation, bytesTransferred: $0)
                return true
            },
            {
                continuation.failure(operation: operation, error: $0)
                return false
            }
        )
}

/// Copies a file to its destination, without a risk for a file that already exists there.
///
/// This writes a temporary file beside the destination first. The file moves to the destination
/// only when it is complete, so a copy that fails does not change an existing file. If the volume
/// can clone files and there is no item at the destination, the temporary file is not necessary.
///
/// These rules apply to an item that already exists at the destination:
///
/// - An update replaces the file that was compared.
/// - A copy never replaces a file. On a volume that ignores the letter case, a different file can
///   appear at the path of a copy.
/// - A folder without any files is replaced, also if it contains other folders.
/// - Any other folder, a symbolic link or a special item causes an error.
///
/// - Parameters:
///   - source: The file.
///   - destination: The path of the copy.
///   - replacingFile: Pass `true` for an update.
///   - onProgress: A function that receives the number of copied bytes.
private func copyIntoPlace(
    _ source: SourceFile,
    to destination: String,
    replacingFile: Bool,
    onProgress: (Int64) -> Void
) -> Result<Void, FileSystemError> {
    if itemKind(at: destination) == .folder, holdsOnlyFolders(destination) {
        removeFolders(at: destination)
    }
    let existing = itemKind(at: destination)
    switch existing {
        case nil:
            break
        case .file where replacingFile:
            break
        case .folder:
            return .failure(
                FileSystemError(
                    operation: .copy, path: source.path, destination: destination,
                    reason: .isADirectory)
            )
        case .file, .other:
            return .failure(
                FileSystemError(
                    operation: .copy, path: source.path, destination: destination,
                    reason: .alreadyExists))
    }
    let directory = URL(fileURLWithPath: destination).deletingLastPathComponent()
        .path(percentEncoded: false)
    return createDirectory(at: directory).flatMap { _ in
        if existing == nil, let cloned = cloneItem(at: source.path, to: destination) {
            return cloned
        }
        let withTemporaryFile = temporaryFile(nextTo: destination)
        return withTemporaryFile { temporary in
            copyFile(source, to: temporary, onProgress: onProgress)
                .flatMap { _ in
                    replacingFile
                        ? moveReplacingItem(at: temporary, to: destination)
                        : moveItem(at: temporary, to: destination)
                }
                .flatMap { _ in copyProtection(from: source.path, to: destination) }
        }
    }
}

/// Copies a file with its attributes to a temporary file.
///
/// A large file is cloned, or copied with progress reports. The copy has no lock and no access
/// control list, because it must move to its destination.
func copyFile(
    _ source: SourceFile,
    to destination: String,
    onProgress: (Int64) -> Void
) -> Result<Void, FileSystemError> {
    let copied =
        if source.attributes.size < minSizeToChunk {
            copyItem(source, to: destination)
        } else if let cloned = cloneItem(at: source.path, to: destination) {
            // A clone needs almost no time, so it does not report progress
            cloned
        } else {
            // This copies only the bytes, so copy the attributes afterward
            copyFileWithProgress(
                from: source.path, to: destination, expectedFileSize: source.attributes.size,
                onProgress: onProgress
            )
            .flatMap { _ in copyAttributes(of: source, to: destination) }
        }
    return copied.flatMap { _ in removeProtection(at: destination) }
}

/// Copies the bytes of a file and reports the progress at intervals.
///
/// - Parameters:
///   - source: The path of the file.
///   - destination: The path of the copy, which must not exist.
///   - expectedFileSize: The size of the file at the start. The copy fails if the size changes.
///   - onProgress: A function that receives the number of copied bytes.
func copyFileWithProgress(
    from source: String,
    to destination: String,
    expectedFileSize: Int64,
    onProgress: (Int64) -> Void
) -> Result<Void, FileSystemError> {
    var lastReported: Int64 = 0
    return copyFileContents(from: source, to: destination) { copied in
        // The caller reports the final number of bytes
        if copied - lastReported >= minSizeToChunk {
            onProgress(copied)
            lastReported = copied
        }
    }
    .flatMap { copied in
        // The destination is a temporary file, so the error contains only the source
        copied == expectedFileSize
            ? .success(())
            : .failure(
                FileSystemError(
                    operation: .copy, path: source,
                    reason: .other("it changed size while being copied")))
    }
}
