import Foundation

/// Makes the list of operations for a sync in any mode.
func planFileOperations(
    diff: DirectoryDifference,
    leftPath: String,
    rightPath: String,
    mode: SyncMode,
    deletions: Bool
) async -> [SyncStep] {
    switch mode {
        case .oneWay:
            planOneWaySync(
                diff: diff, leftPath: leftPath, rightPath: rightPath, deletions: deletions)
        case .twoWay(let conflictResolution):
            await planTwoWaySync(
                diff: diff, leftPath: leftPath, rightPath: rightPath,
                conflictResolution: conflictResolution)
    }
}

/// Makes an operation for a file that has the same relative path on both sides.
func makeFileOperation(
    type: FileOperation.OperationType,
    relativePath: String,
    leftBasePath: String?,
    rightBasePath: String
) -> FileOperation {
    FileOperation(
        type: type,
        relativePath: relativePath,
        left: leftBasePath.map { joinPath($0, relativePath) },
        right: joinPath(rightBasePath, relativePath)
    )
}

/// Makes the list of operations for a one-way sync.
private func planOneWaySync(
    diff: DirectoryDifference,
    leftPath: String,
    rightPath: String,
    deletions: Bool
) -> [SyncStep] {
    // If the new path of a file is not known, its copy looks like a file that only the right side
    // has. A deletion then deletes the copy, so nothing is deleted in this case.
    let unknown = diff.skipReasons.values.filter(\.isPathUnknown).count
    guard !deletions || unknown == 0 else {
        let kept = diff.onlyInRight.count
        let steps = planOneWaySync(
            diff: diff, leftPath: leftPath, rightPath: rightPath, deletions: false)
        guard kept > 0 else {
            return steps
        }
        return steps + [
            .operation(
                FileOperation(
                    type: .skip, relativePath: ".", left: nil, right: rightPath,
                    reason: "nothing is deleted, because the new path of \(unknown) skipped"
                        + " item(s) is unknown: \(kept) file(s) only in the destination stay"))
        ]
    }

    // A file with a new path never replaces a different file that already has this path
    let named = diff.newPaths
    let taken = diff.modified.filter { named[$0] != nil }
    let takenOps = taken.map { path in
        let rightName = diff.rightPath(for: path)
        return FileOperation(
            type: .skip, relativePath: path, left: joinPath(leftPath, path),
            right: joinPath(rightPath, rightName),
            reason: "its new path \(rightName) is taken by a different file",
            newPath: named[path])
    }

    // A sync with deletions also gives the right files the names of the left files. If the names of
    // a pair differ, it copies the left file and then deletes the right file. This applies to similar
    // names and to a different letter case. It does not apply in these cases:
    //
    // - The names differ only in their Unicode form. Swift strings are then equal.
    // - A pattern made the name of the file.
    // - One of the files cannot be read, so it is not known whether the right file is an old copy.
    // - The names differ only in letter case, and a file with a new path keeps the folder in place.
    let kept = foldersOfNamedFiles(diff)
    let renamed =
        deletions
        ? diff.matches.filter { left, right in
            left != right && named[left] == nil && !diff.skipped.contains(left)
                && !(caseFolded(left) == caseFolded(right)
                    && folders(of: right).contains { kept.contains(caseFolded($0)) })
        } : [:]

    let copy = { (path: String) in
        FileOperation(
            type: .copy,
            relativePath: path,
            left: joinPath(leftPath, path),
            right: joinPath(rightPath, named[path] ?? path),
            newPath: named[path]
        )
    }
    let deletion = { (path: String) in
        makeFileOperation(
            type: .delete, relativePath: path, leftBasePath: nil, rightBasePath: rightPath)
    }
    let copyOps = diff.onlyInLeft.map(copy)
    let deleteOps = deletions ? diff.onlyInRight.map(deletion) : []
    let replacements = renamed.keys.sorted().map { path in
        Replacement(copy: copy(path), deletion: deletion(renamed[path] ?? path))
    }

    // If the volume uses both names of a pair for one file, the update writes to the right name, so
    // that there is never a second file. If the names are only similar, the update writes to the
    // left name, and the right file stays.
    let updateOps = diff.modified.subtracting(renamed.keys).subtracting(taken).map {
        relativePath in
        let rightName = diff.rightPath(for: relativePath)
        let inPlace =
            rightName == relativePath
            || namesSameItem(
                joinPath(rightPath, relativePath), joinPath(rightPath, rightName))
        var update = FileOperation(
            type: .update,
            relativePath: relativePath,
            left: joinPath(leftPath, relativePath),
            right: joinPath(rightPath, inPlace ? rightName : relativePath)
        )
        update.replacesComparedFile = inPlace
        return update
    }

    // Deletions come first, because a right file can be in the way of a new file or folder. For the
    // same reason, the pairs come before the other copies.
    let newPaths =
        renamed.isEmpty ? [] : renamed.keys + copyOps.map { $0.newPath ?? $0.relativePath }
    return deleteOps.sortedByPath().map(SyncStep.operation)
        + planReplacements(replacements, copies: newPaths, in: rightPath)
        + (copyOps + updateOps + takenOps).sortedByPath().map(SyncStep.operation)
}

/// Makes the list of operations for a two-way sync, in the order of their paths.
///
/// If the names of a pair are only similar, each side keeps its own name.
@concurrent
private func planTwoWaySync(
    diff: DirectoryDifference,
    leftPath: String,
    rightPath: String,
    conflictResolution: ConflictResolution
) async -> [SyncStep] {
    let copy = { (path: String, source: String, destination: String) in
        SyncStep.operation(
            makeFileOperation(
                type: .copy, relativePath: path, leftBasePath: source, rightBasePath: destination))
    }
    let steps =
        diff.onlyInLeft.map { ($0, copy($0, leftPath, rightPath)) }
        + diff.onlyInRight.map { ($0, copy($0, rightPath, leftPath)) }
        + diff.modified.map { path in
            let conflict = Conflict(
                relativePath: path, left: joinPath(leftPath, path),
                right: joinPath(rightPath, diff.rightPath(for: path)))
            return (path, conflict.resolved(by: conflictResolution))
        }
    return steps.sorted { $0.0 < $1.0 }.map(\.1)
}

/// Returns the right folders that contain a file with a path from a pattern, in lowercase.
///
/// Such a folder keeps its name as long as the file is in it, so a sync cannot change the letter
/// case of the name.
private func foldersOfNamedFiles(_ diff: DirectoryDifference) -> Set<String> {
    Set(diff.newPaths.keys.flatMap { folders(of: diff.rightPath(for: $0)) }.map(caseFolded))
}
