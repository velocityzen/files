import Foundation

/// Copies the differences between two directories, so that they contain the same files.
///
/// The function first compares the directories. It then returns a stream that does the operations
/// one after another and reports the result of each one.
///
/// ```swift
/// let results = await directorySync(
///     left: "Camera", right: "Backup", mode: .oneWay, dryRun: true)
/// for await result in results {
///     switch result {
///         case .success(let success):
///             print(success.operation.type, success.operation.pathDescription)
///         case .failure(let failure):
///             print(failure.localizedDescription)
///     }
/// }
/// ```
///
/// ### Errors
///
/// If the comparison fails, the stream reports one failed operation of the type
/// ``FileOperation/OperationType/compare`` and then ends. If one operation fails, the sync
/// continues with the next one.
///
/// ### Progress of large files
///
/// The copy of a file of 10 MiB or more can report several successful results. Each one has the
/// number of bytes that are copied until then. Properties such as `succeeded` of the array of
/// results use only the last result of each operation.
///
/// ### Cancellation
///
/// If you cancel the task during the comparison, nothing changes, and the stream reports one
/// `CancellationError`. If you cancel the task that reads the stream, or stop reading the stream,
/// the sync stops after the current operation. There is never an incomplete file at a destination.
///
/// - Parameters:
///   - leftPath: The path of the left directory, which is the source of a one-way sync.
///   - rightPath: The path of the right directory, which is the destination of a one-way sync.
///   - mode: The direction of the sync.
///   - recursive: Pass `false` to ignore subdirectories.
///   - deletions: Pass `true` to delete all files that exist only on the right side, and the
///     folders that are then empty. A right file whose name is only similar to the name of a left
///     file is also deleted, and the left file is copied. This has no effect in a two-way sync.
///   - allowEmptySource: Pass `true` to delete all right files if the left directory has no files.
///     The default is `false`: the sync then changes nothing and reports
///     ``DirectorySyncError/emptySource(_:deletions:)``.
///   - showMoreRight: Pass `true` to also report files that exist only on the right side, without a
///     change to them. This includes only files in folders that have files but no subfolders on the
///     left side. It applies only to a one-way sync without deletions.
///   - dryRun: Pass `true` to report all operations as successful but change nothing.
///   - ignore: The rules for the files to ignore. If it is `nil`, the function loads the rules from
///     the `.filesignore` files.
///   - matchPrecision: The minimum similarity of two file names that match, from 0.0 to 1.0. With
///     1.0, only equal names match. If a one-way sync without deletions updates a file with a
///     similar name, it writes the new file beside the old one.
///   - sizeTolerance: The maximum difference in size between two files with similar names, as a
///     part of the smaller size. With 0.0, the content of the files must be equal.
///   - concurrentReads: The maximum number of pairs of files to compare at the same time.
///   - patterns: The patterns that make new paths for images, music and videos from their tags. A
///     copy to a new path never replaces a file. If the new path of a file is not known, the sync
///     deletes nothing. You can use patterns only in a one-way sync.
///   - onTagsRead: A function that receives the progress while the tags are read. This occurs
///     before the first operation.
/// - Returns: A stream of the results, in the order of the operations.
public func directorySync(
    left leftPath: String,
    right rightPath: String,
    mode: SyncMode,
    recursive: Bool = true,
    deletions: Bool = false,
    allowEmptySource: Bool = false,
    showMoreRight: Bool = false,
    dryRun: Bool = false,
    ignore: Ignore? = nil,
    matchPrecision: Double = 1.0,
    sizeTolerance: Double = 0.0,
    concurrentReads: Int = defaultConcurrentReads,
    patterns: PathPatterns = PathPatterns(),
    onTagsRead: TagsReadHandler? = nil
) async -> AsyncStream<OperationResult> {
    if case .twoWay = mode, !patterns.isEmpty {
        let error = DirectorySyncError.patternsInTwoWaySync
        return .fastFail(
            on: FileOperation.compareOperation(
                leftPath: leftPath, rightPath: rightPath, error: error.localizedDescription),
            with: error)
    }

    let rightMode: IncludeOnlyInRight =
        switch mode {
            case .oneWay:
                deletions ? .all : showMoreRight ? .leafFoldersOnly : .none
            case .twoWay:
                .all
        }

    // If one directory is inside the other, a sync can cause damage. If the source is inside the
    // destination, a sync with deletions deletes the source. If the destination is inside the
    // source, each sync copies the destination into itself.
    if let (inner, outer) = nested(leftPath, rightPath) {
        return .fastFail(
            on: FileOperation.compareOperation(
                leftPath: leftPath, rightPath: rightPath, error: "\(inner) is inside \(outer)"),
            with: DirectorySyncError.nestedDirectories(inner, outer))
    }

    let ignore =
        if let ignore { ignore } else {
            await Ignore.load(leftPath: leftPath, rightPath: rightPath)
        }

    let diffResult = await directoryDifference(
        left: leftPath,
        right: rightPath,
        recursive: recursive,
        includeOnlyInRight: rightMode,
        ignore: ignore,
        matchPrecision: matchPrecision,
        sizeTolerance: sizeTolerance,
        concurrentReads: concurrentReads,
        patterns: patterns,
        onTagsRead: onTagsRead
    )

    if Task.isCancelled {
        return .fastFail(
            on: FileOperation.compareOperation(
                leftPath: leftPath, rightPath: rightPath, error: "cancelled"),
            with: CancellationError())
    }

    let diff: DirectoryDifference
    switch diffResult {
        case .success(let result):
            diff = result
        case .failure(let diffError):
            let error = DirectorySyncError.from(error: diffError)
            let operation = FileOperation.compareOperation(
                leftPath: leftPath,
                rightPath: rightPath,
                error: error.localizedDescription
            )

            return .fastFail(
                on: operation,
                with: error
            )
    }

    if case .oneWay = mode, deletions, !allowEmptySource, !diff.hasLeftFiles,
        !diff.onlyInRight.isEmpty
    {
        let error = DirectorySyncError.emptySource(leftPath, deletions: diff.onlyInRight.count)
        return .fastFail(
            on: FileOperation.compareOperation(
                leftPath: leftPath, rightPath: rightPath, error: error.localizedDescription),
            with: error)
    }

    // Operations have absolute paths. Resolve the two directories only once.
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)

    var steps = await planFileOperations(
        diff: diff,
        leftPath: leftBase,
        rightPath: rightBase,
        mode: mode,
        deletions: deletions
    )

    // The sync never changes items that are not files or folders, such as symbolic links. It also
    // does not copy files for which a pattern gives no usable path. If a file cannot be read, the
    // sync did not do its work, so this is an error.
    steps += diff.skipped.sorted().map { path in
        let reason = diff.skipReason(for: path)
        let operation = FileOperation(
            type: .skip, relativePath: path, left: joinPath(leftBase, path),
            right: joinPath(rightBase, diff.rightPath(for: path)),
            reason: reason.description, newPath: diff.newPaths[path])
        return if case .unreadableFile(let error) = reason {
            .failure(OperationError(operation: operation, error: error))
        } else {
            .operation(operation)
        }
    }

    if rightMode == .leafFoldersOnly {
        steps += diff.onlyInRight
            .map {
                makeFileOperation(
                    type: .info,
                    relativePath: $0,
                    leftBasePath: leftBase,
                    rightBasePath: rightBase
                )
            }
            .sortedByPath()
            .map(SyncStep.operation)
    }

    if dryRun {
        var operations = steps.flatMap(\.operations)
        let failures = steps.compactMap(\.failure)
        let isNamed = { (operation: FileOperation) in
            operation.type == .copy && operation.newPath != nil
        }
        let named = operations.filter(isNamed).map(\.relativePath)
        guard !named.isEmpty else {
            return .flush(operations: operations, failures: failures)
        }
        let rightOnly = await diff.rightOnlySizes(
            in: rightBase, knowsAll: rightMode == .all, recursive: recursive, ignore: ignore)
        switch rightOnly {
            case .success(let sizes):
                let copies = await existingCopies(
                    of: named, in: leftBase, among: sizes, in: rightBase,
                    concurrentReads: max(1, concurrentReads))
                for index in operations.indices where isNamed(operations[index]) {
                    operations[index].existingPath = copies[operations[index].relativePath]
                }
                return .flush(operations: operations, failures: failures)
            case .failure(let diffError):
                let error = DirectorySyncError.from(error: diffError)
                return .fastFail(
                    on: FileOperation.compareOperation(
                        leftPath: leftPath, rightPath: rightPath,
                        error: error.localizedDescription),
                    with: error)
        }
    }

    return runStream(of: steps)
}

/// The direction of a sync.
public enum SyncMode: Sendable {
    /// Change only the right side, so that it gets the files of the left side.
    case oneWay
    /// Change both sides, so that each side gets the files that only the other side has.
    case twoWay(conflictResolution: ConflictResolution)
}

/// An error that prevents a sync or stops one of its operations.
public enum DirectorySyncError: Error, Sendable, LocalizedError {
    /// There is no directory at this path.
    case invalidDirectory(String)
    /// A directory or a file cannot be read. The text gives the reason.
    case accessDenied(String)
    /// An operation failed. The text gives the reason.
    case operationFailed(String)
    /// The sync did not delete the old right file, because the copy of this left file failed.
    case keptWithoutCopy(of: String)
    /// The first directory is inside the second one, so the sync cannot keep their files apart.
    case nestedDirectories(String, String)
    /// The left directory has no files, so a sync with deletions deletes all right files.
    ///
    /// The folder of a drive that is not connected is often empty. The number is the number of the
    /// right files.
    case emptySource(String, deletions: Int)
    /// The sync has two directions, but also patterns.
    ///
    /// A pattern makes a path from the tags of a file. The opposite direction is not possible.
    case patternsInTwoWaySync

    /// A description of the error for the user.
    public var errorDescription: String? {
        switch self {
            case .nestedDirectories(let inner, let outer): "\(inner) is inside \(outer)"
            case .patternsInTwoWaySync:
                "Patterns name files in one direction only, so two-way sync can't use them"
            case .emptySource(let path, let deletions):
                "\(path) has no files, and a mirror of it deletes \(deletions) file(s)."
                    + " Nothing was deleted"
            case .invalidDirectory(let path): "Invalid directory: \(path)"
            case .accessDenied(let message): "Access denied: \(message)"
            case .keptWithoutCopy(let path): "Kept, because the copy of \(path) failed"
            case .operationFailed(let message): "Operation failed: \(message)"
        }
    }

    /// Converts an error of a comparison to an error of a sync.
    static func from(error: DirectoryDifferenceError) -> DirectorySyncError {
        switch error {
            case .invalidDirectory(let path):
                return .invalidDirectory(path)
            case .accessDenied(let message):
                return .accessDenied(message)
        }
    }
}

/// Finds out whether one directory is inside the other. This resolves symbolic links.
///
/// - Returns: The path of the inner directory and the path of the outer one, or `nil` if the
///   directories are separate.
private func nested(_ left: String, _ right: String) -> (inner: String, outer: String)? {
    let resolve = { (path: String) in
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().pathComponents
    }
    let (leftComponents, rightComponents) = (resolve(left), resolve(right))
    if leftComponents.count > rightComponents.count,
        leftComponents.starts(with: rightComponents)
    {
        return (left, right)
    }
    if rightComponents.count > leftComponents.count,
        rightComponents.starts(with: leftComponents)
    {
        return (right, left)
    }
    return nil
}
