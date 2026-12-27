import FP
import FPBracket
import Foundation

/// Gives right folders the letter case of the left folders.
///
/// This changes only a folder in which all files are old files of a pair. The sync deletes all of
/// them, so a new folder with the new name can take its place. If this fails, the folder keeps its
/// name, and the sync continues.
func renameFolders(_ names: [FolderName], holdingOnly oldFiles: Set<String>, in directory: String) {
    for name in names {
        let old = joinPath(directory, name.old)
        guard namesSameItem(old, joinPath(directory, name.new)),
            holdsOnly(name.old, in: directory, where: oldFiles.contains)
        else {
            continue
        }
        let new = joinPath(
            (old as NSString).deletingLastPathComponent, (name.new as NSString).lastPathComponent)
        _ = renameItem(at: old, to: new)
    }
}

/// Returns `true` if a condition is true for each file in a folder, and no folder in it is empty.
private func holdsOnly(
    _ folder: String, in directory: String, where condition: (String) -> Bool
) -> Bool {
    guard
        let names = try? FileManager.default.contentsOfDirectory(
            atPath: joinPath(directory, folder)), !names.isEmpty
    else {
        return false
    }
    return names.allSatisfy { name in
        let path = joinPath(folder, name)
        return itemKind(at: joinPath(directory, path)) == .folder
            ? holdsOnly(path, in: directory, where: condition) : condition(path)
    }
}

/// What happened to the files of a pair after the copy of the left file.
enum ReplacementState {
    /// The copy failed, and the old file is still there.
    case failed
    /// The new file is beside the old one.
    case copied
    /// The volume uses both names for one file, and it is now the new file.
    case replaced
}

/// Copies the left file of a pair. The old right file stays until the new one is complete.
///
/// If the volume uses both names for one file, the new file replaces the old one, and the file then
/// gets the new letter case.
func copyNewFile(
    of replacement: Replacement, with continuation: AsyncStream<OperationResult>.Continuation
) -> ReplacementState {
    let old = replacement.deletion.right
    let new = replacement.copy.right
    guard namesSameItem(old, new) else {
        return copyOperation(for: replacement.copy, with: continuation) ? .copied : .failed
    }
    let isReplaced = reportCopy(for: replacement.copy, with: continuation) { source, onProgress in
        let withTemporaryFile = temporaryFile(nextTo: old)
        return withTemporaryFile { temporary in
            copyFile(source, to: temporary, onProgress: onProgress)
                .flatMap { _ in moveReplacingItem(at: temporary, to: old) }
                .flatMap { _ in renameItem(at: old, to: new) }
                .flatMap { _ in copyProtection(from: source.path, to: new) }
        }
    }
    return isReplaced ? .replaced : .failed
}

/// Deletes the right file of a pair if there is a new file, and reports the result.
func deleteOldFile(
    of replacement: Replacement, after state: ReplacementState,
    with continuation: AsyncStream<OperationResult>.Continuation
) {
    switch state {
        case .failed:
            continuation.failure(
                operation: replacement.deletion,
                error: DirectorySyncError.keptWithoutCopy(of: replacement.copy.relativePath))
        case .replaced:
            continuation.success(operation: replacement.deletion, bytesTransferred: 0)
        case .copied:
            // After a power failure, the new file must not be incomplete if the old one is gone
            continuation.yield(
                storeOnDisk(replacement.copy.right)
                    .mapError { OperationError(operation: replacement.deletion, error: $0) }
                    .flatMap { _ in deleteOperation(for: replacement.deletion) })
    }
}
