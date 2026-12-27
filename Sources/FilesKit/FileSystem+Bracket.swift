import FP
import FPBracket
import Foundation

/// Creates a temporary directory for as long as the body of the bracket runs.
///
/// The bracket deletes the directory and its content when the body returns.
///
/// - Parameter prefix: The start of the name of the directory.
func temporaryDirectory(prefix: String) -> Bracket<String, FileSystemError> {
    let path = URL.temporaryDirectory.appending(path: "\(prefix)-\(UUID().uuidString)")
        .path(percentEncoded: false)
    return Bracket(
        acquire: {
            OngoingWork.shared.add([path])
            return OngoingWork.shared.creating { createDirectory(at: path) }.as(path)
        },
        dispose: { path in
            defer { OngoingWork.shared.remove([path]) }
            return discardingFailure(removeItemIfPresent)(path)
        }
    )
}

/// Returns a path for a temporary file in the same directory as its destination.
///
/// Write the file at this path first, and then move it to the destination. The bracket deletes a
/// file that is still at the path when the body returns, so an incomplete file never stays there.
///
/// - Parameter destination: The path of the final file. ``TemporaryFileName`` uses its extension.
func temporaryFile(nextTo destination: String) -> Bracket<String, FileSystemError> {
    let url = URL(fileURLWithPath: destination)
    let path = url.deletingLastPathComponent()
        .appending(path: TemporaryFileName.make(fileExtension: url.pathExtension))
        .path(percentEncoded: false)
    return temporaryItems([path]).map { $0[0] }
}

/// Returns one path for a temporary file in each of the folders.
///
/// The bracket deletes the files that are still at their paths when the body returns.
func temporaryFiles(in folders: [String]) -> Bracket<[String], FileSystemError> {
    temporaryItems(folders.map { joinPath($0, TemporaryFileName.make()) })
}

/// Deletes the files at the paths when the body of the bracket returns, or when a signal ends the
/// program.
private func temporaryItems(_ paths: [String]) -> Bracket<[String], FileSystemError> {
    Bracket(
        acquire: {
            OngoingWork.shared.add(paths)
            return .success(paths)
        },
        dispose: { paths in
            for path in paths {
                // Usually the file is not here now, because it moved to its destination. `unlink` is
                // five times faster in this case than FileManager, which also creates an error.
                _ = unlink(path)
            }
            OngoingWork.shared.remove(paths)
            return .success(())
        }
    )
}

/// Opens a file to read it, and closes it when the body of the bracket returns.
func openForReading(_ path: String) -> Bracket<OpenFile, FileSystemError> {
    Bracket(
        acquire: { openFileDescriptor(forReadingAt: path) },
        dispose: closeFileDescriptor
    )
}

/// Creates a file to write to it, and closes it when the body of the bracket returns.
///
/// This fails if an item already exists at the path. A symbolic link also counts, so the bytes can
/// never go to a different file.
func createForWriting(_ path: String) -> Bracket<OutputFile, FileSystemError> {
    Bracket(
        acquire: { createFileDescriptor(forWritingAt: path) },
        dispose: closeFileDescriptor
    )
}

/// Opens a file to change bytes in it, and closes it when the body of the bracket returns.
///
/// The file must already exist, and its content stays.
func openForUpdating(_ path: String) -> Bracket<OutputFile, FileSystemError> {
    Bracket(
        acquire: { openFileDescriptor(forUpdatingAt: path) },
        dispose: closeFileDescriptor
    )
}

/// Returns a cleanup function that always succeeds.
///
/// If a cleanup fails, its error must not replace the result of the work before it.
private func discardingFailure(
    _ cleanup: @escaping (String) -> Result<Void, FileSystemError>
) -> (String) -> Result<Void, FileSystemError> {
    { path in cleanup(path).orElse { _ in .success(()) } }
}
