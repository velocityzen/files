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
            // An error of the cleanup must not replace the result of the work before it
            _ = removeItem(at: path)
            OngoingWork.shared.remove([path])
            return .success(())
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
///
/// This follows symbolic links.
func openForReading(_ path: String) -> Bracket<OpenFile, FileSystemError> {
    Bracket(
        acquire: {
            let descriptor = open(path, O_RDONLY | O_CLOEXEC)
            return descriptor >= 0
                ? .success(OpenFile(descriptor: descriptor, path: path))
                : .failure(posixFailure(.read, path: path))
        },
        dispose: { file in
            // No data can be lost, so an error does not matter
            _ = close(file.descriptor)
            return .success(())
        }
    )
}

/// Creates a file to write to it, and closes it when the body of the bracket returns.
///
/// This fails if an item already exists at the path. A symbolic link also counts, so the bytes can
/// never go to a different file.
func createForWriting(_ path: String) -> Bracket<OutputFile, FileSystemError> {
    Bracket(
        acquire: {
            OngoingWork.shared.creating {
                let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
                return descriptor >= 0
                    ? .success(OutputFile(descriptor: descriptor, path: path))
                    : .failure(posixFailure(.write, path: path))
            }
        },
        dispose: closeFileDescriptor
    )
}

/// Opens a file to change bytes in it, and closes it when the body of the bracket returns.
///
/// The file must already exist, and its content stays.
func openForUpdating(_ path: String) -> Bracket<OutputFile, FileSystemError> {
    Bracket(
        acquire: {
            let descriptor = open(path, O_WRONLY | O_CLOEXEC)
            return descriptor >= 0
                ? .success(OutputFile(descriptor: descriptor, path: path))
                : .failure(posixFailure(.write, path: path))
        },
        dispose: closeFileDescriptor
    )
}
