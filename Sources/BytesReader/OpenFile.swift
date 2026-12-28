import FPBracket
import Foundation

/// Returns a bracket that opens a file, passes it to your closure, and closes it.
///
/// FileType and Bytes both read a file that is already open. So one open file is enough for the
/// type and for the tags.
///
/// - Parameter path: The path of the file. The bracket follows symbolic links.
@usableFromInline
func openFile(at path: String) -> Bracket<FileHandle, MediaTagsError> {
    Bracket(
        acquire: {
            // For the system the path ends at the first NUL, so it would open a different file
            guard path.utf8.firstIndex(of: 0) == nil else {
                return .failure(.unreadable("its path contains a NUL character"))
            }
            // Without O_NONBLOCK, opening a named pipe waits until a program writes to it
            let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
            return descriptor >= 0
                ? .success(FileHandle(fileDescriptor: descriptor, closeOnDealloc: false))
                : .failure(.unreadable(reason(ofError: errno)))
        },
        // Nothing was written, so a failure to close the file loses no data
        dispose: { file in
            _ = close(file.fileDescriptor)
            return .success(())
        }
    )
}

/// Returns the words for a system error, as Bytes and FileType write them.
private func reason(ofError number: Int32) -> String {
    switch number {
        case ENOENT: "no such file or directory"
        case EACCES, EPERM: "permission denied"
        default: POSIXError(POSIXErrorCode(rawValue: number) ?? .EIO).localizedDescription
    }
}
