import Bytes
import FileType
import Foundation

/// Returns the type of a file from its content.
///
/// - Parameter path: The path of the file. The function follows symbolic links.
/// - Returns: The type, or `nil` if it is not known. The result is a failure if the system cannot
///   read the file.
func fileType(at path: String) -> Result<FileTypeExtension?, FileSystemError> {
    let withFile = ByteReader.file(at: path)
    return withFile { reader in FileType.read(from: reader) }
        .map { $0?.type }
        .mapError { FileSystemError($0, path: path) }
}

extension FileSystemError {
    /// Creates the error for a file that `ByteReader` cannot read.
    init(_ error: ByteReaderError, path: String) {
        let reason: Reason =
            switch error {
                case .unreadable(_, let code?): Reason(POSIXError(code))
                case .unreadable(let reason, code: nil): .other(reason)
                case .damaged, .readLimitExceeded: .other(error.description)
            }
        self.init(operation: .read, path: path, reason: reason)
    }
}
