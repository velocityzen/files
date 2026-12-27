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
        acquire: { createDirectory(at: path).as(path) },
        dispose: discardingFailure(removeItemIfPresent)
    )
}

/// The text that the name of each temporary file contains.
///
/// It identifies a file that an interrupted command did not delete.
let temporaryFileMarker = ".files-tmp"

/// Returns a path for a temporary file in the same directory as its destination.
///
/// Write the file at this path first, and then move it to the destination. The bracket deletes a
/// file that is still at the path when the body returns, so an incomplete file never stays there.
///
/// The name is hidden. It has a random identifier, ``temporaryFileMarker`` and the extension of the
/// destination, because `AVAudioFile` uses the extension to choose the format. It does not have the
/// name of the destination, which can already have the maximum length. The extension is also
/// missing if it is too long.
///
/// - Parameter destination: The path of the final file.
func temporaryFile(nextTo destination: String) -> Bracket<String, FileSystemError> {
    let url = URL(fileURLWithPath: destination)
    let name = ".\(UUID().uuidString)\(temporaryFileMarker)"
    let fileExtension = url.pathExtension
    let fits = name.utf8.count + 1 + fileExtension.utf8.count <= Int(NAME_MAX)
    let path = url.deletingLastPathComponent()
        .appending(path: fileExtension.isEmpty || !fits ? name : "\(name).\(fileExtension)")
        .path(percentEncoded: false)
    return Bracket(
        acquire: { .success(path) },
        dispose: { path in
            // Usually the file is not here now, because it moved to its destination. `unlink` is
            // five times faster in this case than FileManager, which also creates an error.
            _ = unlink(path)
            return .success(())
        }
    )
}

/// Returns one path for a temporary file in each of the folders.
///
/// The bracket deletes the files that are still at their paths when the body returns.
func temporaryFiles(in folders: [String]) -> Bracket<[String], FileSystemError> {
    Bracket(
        acquire: {
            .success(folders.map { joinPath($0, ".\(UUID().uuidString)\(temporaryFileMarker)") })
        },
        dispose: { paths in
            for path in paths {
                _ = unlink(path)
            }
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
