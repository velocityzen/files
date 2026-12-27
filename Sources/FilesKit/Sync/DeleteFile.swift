import FP
import Foundation

/// Deletes a file, and then each parent folder that is empty after that.
///
/// This does not delete the right directory itself. It is necessary to delete empty folders,
/// because a left file can have the same path as such a folder.
func deleteOperation(for operation: FileOperation) -> OperationResult {
    removeItemIfPresent(at: operation.right)
        .map {
            var folder = URL(fileURLWithPath: operation.right)
            for _ in 1..<max(1, operation.relativePath.split(separator: "/").count) {
                folder.deleteLastPathComponent()
                // `rmdir` deletes a folder only if it is empty
                guard rmdir(folder.path(percentEncoded: false)) == 0 else {
                    break
                }
            }
            return OperationSuccess(operation: operation, bytesTransferred: 0)
        }
        .mapError { OperationError(operation: operation, error: $0) }
}

/// Returns `true` if there is no file in a folder or in any of its subfolders.
///
/// - Parameters:
///   - path: The path of the folder.
///   - isIgnored: A condition for files that do not count.
func holdsOnlyFolders(_ path: String, and isIgnored: (String) -> Bool = { _ in false }) -> Bool {
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
        return false
    }
    return names.allSatisfy { name in
        let item = joinPath(path, name)
        return itemKind(at: item) == .folder
            ? holdsOnlyFolders(item, and: isIgnored) : isIgnored(item)
    }
}

/// Deletes a folder that contains only folders. The deepest folders are deleted first.
func removeFolders(at path: String) {
    for name in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] {
        removeFolders(at: joinPath(path, name))
    }
    // `rmdir` deletes a folder only if it is empty
    _ = rmdir(path)
}
