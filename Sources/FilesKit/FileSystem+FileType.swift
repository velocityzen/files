import FileType
import Foundation

/// Returns the type of a file from its content.
///
/// - Parameter path: The path of the file. The function follows symbolic links.
/// - Returns: The type, or `nil` if it is not known. The result is a failure if the system cannot
///   read the file.
func fileType(at path: String) -> Result<FileTypeExtension?, FileSystemError> {
    FileType.read(from: URL(filePath: path))
        .map { $0?.type }
        .mapError { error in
            let reason = error.code.map { FileSystemError.Reason(POSIXError($0)) }
            return FileSystemError(
                operation: .read, path: path, reason: reason ?? .other(error.reason))
        }
}
