import FP
import FPBracket
import Foundation

/// Replaces old files that are in the way of the new files.
///
/// This first copies all left files to temporary files. Then it deletes the old files, and moves the
/// new files into place, which needs almost no time. If a copy fails, its old file stays, and so do
/// the old files whose new files then have no place.
func runBlocked(
    _ replacements: [Replacement], in directory: String,
    with continuation: AsyncStream<OperationResult>.Continuation
) {
    let withTemporaryFiles = temporaryFiles(
        in: replacements.map { nearestFolder(of: $0.copy.relativePath, in: directory) })
    _ = withTemporaryFiles { temporaries -> Result<Void, FileSystemError> in
        let copies = zip(replacements, temporaries).map(BlockedCopy.init)
        let complete = withPlace(copies.map { $0.completed() }, in: directory)
        // Between the deletion and the move, only the temporary files have the content
        let placed = OngoingWork.shared.withoutInterruption { place(complete, in: directory) }
        for copy in placed {
            report(copy, with: continuation)
        }
        return .success(())
    }
}

/// A new file that is not yet at its destination.
private struct BlockedCopy {
    let replacement: Replacement
    /// The path of the new file until all old files are gone.
    let temporary: String
    /// The number of bytes in the file, or the reason why there is no new file.
    var result: Result<Int64, FileSystemError> = .success(0)

    init(_ replacement: Replacement, _ temporary: String) {
        self.replacement = replacement
        self.temporary = temporary
    }

    var isComplete: Bool {
        if case .success = result { true } else { false }
    }

    /// Copies the left file to the temporary file, and waits until it is on the disk.
    func completed() -> BlockedCopy {
        with(
            result: SourceFile.load(replacement.copy.left ?? "").flatMap { source in
                copyFile(source, to: temporary) { _ in }
                    .flatMap { _ in storeOnDisk(temporary) }
                    .map { source.attributes.size }
            })
    }

    func with(result: Result<Int64, FileSystemError>) -> BlockedCopy {
        var copy = self
        copy.result = result
        return copy
    }
}

/// Finds the copies that have a place after the deletion of the old files. The other copies fail.
///
/// If a copy fails, its old file stays and can be in the way of a different copy. This therefore
/// repeats until no more copies fail.
private func withPlace(_ copies: [BlockedCopy], in directory: String) -> [BlockedCopy] {
    let oldFiles = Set(
        copies.filter(\.isComplete).compactMap { itemIdentity(at: $0.replacement.deletion.right) })
    let checked = copies.map { copy in
        guard copy.isComplete,
            !hasPlace(copy.replacement.copy, in: directory, without: oldFiles)
        else {
            return copy
        }
        return copy.with(
            result: .failure(
                FileSystemError(
                    operation: .copy, path: copy.replacement.copy.left ?? "",
                    destination: copy.replacement.copy.right, reason: .alreadyExists)))
    }
    return checked.count(where: \.isComplete) == copies.count(where: \.isComplete)
        ? checked : withPlace(checked, in: directory)
}

/// Returns `true` if only old files are in the way of a copy.
private func hasPlace(
    _ copy: FileOperation, in directory: String, without oldFiles: Set<ItemIdentity>
) -> Bool {
    let isOld = { path in itemIdentity(at: path).map(oldFiles.contains) ?? false }
    for folder in folders(of: copy.relativePath) {
        let path = joinPath(directory, folder)
        switch itemKind(at: path) {
            case nil: return true
            case .file: return isOld(path)
            case .folder, .other: continue
        }
    }
    return switch itemKind(at: copy.right) {
        case nil: true
        case .file: isOld(copy.right)
        case .folder: holdsOnlyFolders(copy.right, and: isOld)
        case .other: false
    }
}

/// Deletes the old files of all complete copies, and moves the new files into place.
private func place(_ copies: [BlockedCopy], in directory: String) -> [BlockedCopy] {
    for copy in copies where copy.isComplete {
        // If this fails, the move fails too
        _ = deleteOperation(for: copy.replacement.deletion)
    }
    return copies.map { copy in
        guard copy.isComplete else {
            return copy
        }
        let moved = move(copy.temporary, to: copy.replacement.copy.right)
        if case .failure = moved {
            // The old file is gone, so the new file takes its place. The next sync tries again
            _ = move(copy.temporary, to: copy.replacement.deletion.right)
        }
        return copy.with(
            result:
                moved
                .flatMap { _ in
                    copyProtection(
                        from: copy.replacement.copy.left ?? "", to: copy.replacement.copy.right)
                }
                .flatMap { _ in copy.result })
    }
}

/// Moves a complete file to its destination, and creates the folders for it.
private func move(_ temporary: String, to destination: String) -> Result<Void, FileSystemError> {
    if itemKind(at: destination) == .folder {
        removeFolders(at: destination)
    }
    return createDirectory(at: (destination as NSString).deletingLastPathComponent)
        .flatMap { _ in moveItem(at: temporary, to: destination) }
}

/// Reports the copy and the deletion of one pair.
private func report(
    _ copy: BlockedCopy, with continuation: AsyncStream<OperationResult>.Continuation
) {
    switch copy.result {
        case .success(let size):
            continuation.success(operation: copy.replacement.copy, bytesTransferred: size)
            continuation.success(operation: copy.replacement.deletion, bytesTransferred: 0)
        case .failure(let error):
            continuation.failure(operation: copy.replacement.copy, error: error)
            deleteOldFile(of: copy.replacement, after: .failed, with: continuation)
    }
}

/// Returns the deepest folder that exists above a file.
///
/// The file needs this folder, so the sync does not delete it.
private func nearestFolder(of relativePath: String, in directory: String) -> String {
    folders(of: relativePath).map { joinPath(directory, $0) }
        .prefix { itemKind(at: $0) == .folder }
        .last ?? directory
}
