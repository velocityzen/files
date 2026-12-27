import FP
import Foundation

/// The minimum size of a file whose copy reports its progress, in bytes.
///
/// A clone of a file needs almost no time, so it never reports progress.
let minSizeToChunk = copyChunkSize * 10

/// An operation of a sync on one file.
public struct FileOperation: Sendable, Equatable, Hashable {
    /// The type of an operation.
    public enum OperationType: Sendable, CustomStringConvertible {
        /// Copy a file that the other side does not have.
        case copy
        /// Delete a file that exists only on the right side.
        case delete
        /// Replace a file with the version from the other side.
        case update
        /// Report a file that exists only on the right side, and change nothing.
        case info
        /// Leave a file as it is. ``FileOperation/reason`` says why.
        case skip
        /// Compare the two directories. An operation of this type is only for an error that occurs
        /// before the first change.
        case compare

        /// The symbol of the operation in the output of a command, such as `+` for a copy.
        public var description: String {
            switch self {
                case .copy: "+"
                case .delete: "-"
                case .update: "^"
                case .info: "i"
                case .skip: "!"
                case .compare: "❌"
            }
        }
    }

    /// The type of the operation.
    public let type: OperationType
    /// The path of the file, relative to its directory.
    ///
    /// For an operation of the type ``OperationType/compare``, this is the text of the error.
    public let relativePath: String
    /// The absolute path of the file to read, or `nil` if the operation reads no file.
    ///
    /// In a two-way sync, this file can be on the right side, because the sync can copy in both
    /// directions.
    public let left: String?
    /// The absolute path of the file to write or to delete.
    public let right: String
    /// The reason why the sync leaves the file as it is, for the type ``OperationType/skip``.
    public internal(set) var reason: String? = nil
    /// The relative path that a pattern gives the copy, or `nil` if the path does not change.
    public internal(set) var newPath: String? = nil
    /// The relative path of a file in the destination that already has the same content.
    ///
    /// The sync looks for such a file only in a dry run, and only for a copy with a new path. It
    /// tells the user that the destination gets the same content twice.
    public internal(set) var existingPath: String? = nil
    /// A Boolean value that indicates whether an update replaces the file that was compared.
    ///
    /// It is `false` for a one-way update of two files with different names. The new file then gets
    /// the name of the left file, and the right file stays. Like a copy, this update never replaces
    /// a file.
    var replacesComparedFile = true

    /// The relative path of the file, with its new path if a pattern gives it one.
    ///
    /// For example: `DCIM/IMG_0001.JPG -> 2026/IMG_0001.JPG`
    public var pathDescription: String {
        relativePath.arrow(to: newPath)
    }

    /// Creates an operation that represents an error of the whole comparison.
    ///
    /// - Parameters:
    ///   - leftPath: The path of the left directory.
    ///   - rightPath: The path of the right directory.
    ///   - error: The text of the error, which becomes the ``relativePath``.
    public static func compareOperation(leftPath: String, rightPath: String, error: String)
        -> FileOperation
    {
        FileOperation(
            type: .compare,
            relativePath: error,
            left: leftPath,
            right: rightPath
        )
    }
}

extension [FileOperation] {
    /// Returns the operations in the order of their paths.
    ///
    /// This sorts the indexes of the array, not the operations. A sort of the operations is slower,
    /// because each comparison copies all fields of two operations.
    func sortedByPath() -> [FileOperation] {
        indices.sorted { self[$0].relativePath < self[$1].relativePath }.map { self[$0] }
    }
}

extension String {
    /// Returns the path with its new path, such as `old -> new`.
    ///
    /// - Parameter newPath: The new path. If it is `nil` or the same path, the result has no arrow.
    package func arrow(to newPath: String?) -> String {
        newPath.map { $0 == self ? self : "\(self) -> \($0)" } ?? self
    }
}

/// The rule for a two-way sync when a file is different on both sides.
public enum ConflictResolution: Sendable {
    /// Keep the file with the later modification date.
    case keepNewest
    /// Keep the file on the left side.
    case keepLeft
    /// Keep the file on the right side.
    case keepRight
    /// Keep both files as they are.
    case skip
}

/// The direction of a sync.
public enum SyncMode: Sendable {
    /// Change only the right side, so that it gets the files of the left side.
    case oneWay
    /// Change both sides, so that each side gets the files that only the other side has.
    case twoWay(conflictResolution: ConflictResolution)
}

/// An operation that succeeded.
public struct OperationSuccess: Sendable {
    /// The operation.
    public let operation: FileOperation
    /// The number of bytes that the operation copied until now.
    public let bytesTransferred: Int64
}

/// An operation that failed.
public struct OperationError: Error, Sendable {
    /// The operation.
    public let operation: FileOperation
    /// The reason why the operation failed.
    public let error: Error

    /// A description of the error for the user.
    public var localizedDescription: String {
        "\(error.localizedDescription)"
    }
}

/// The result of one operation of a sync.
public typealias OperationResult = Result<OperationSuccess, OperationError>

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

    let planResult = await planFileOperations(
        diff: diff,
        leftPath: leftBase,
        rightPath: rightBase,
        mode: mode,
        deletions: deletions
    )

    var steps: [SyncStep]
    switch planResult {
        case .success(let planned):
            steps = planned
        case .failure(let planError):
            let operation = FileOperation.compareOperation(
                leftPath: leftPath,
                rightPath: rightPath,
                error: "Planning failed: \(planError.localizedDescription)"
            )

            return .fastFail(
                on: operation,
                with: planError
            )
    }

    // The sync never changes items that are not files or folders, such as symbolic links. It also
    // does not copy files for which a pattern gives no usable path. If a file cannot be read, the
    // sync did not do its work, so this is an error.
    steps += diff.skipped.map { path in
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

/// Makes the list of operations for a sync in any mode.
private func planFileOperations(
    diff: DirectoryDifference,
    leftPath: String,
    rightPath: String,
    mode: SyncMode,
    deletions: Bool
) async -> Result<[SyncStep], DirectorySyncError> {
    switch mode {
        case .oneWay:
            return .success(
                planOneWaySync(
                    diff: diff, leftPath: leftPath, rightPath: rightPath, deletions: deletions))
        case .twoWay(let conflictResolution):
            return await planTwoWaySync(
                diff: diff,
                leftPath: leftPath,
                rightPath: rightPath,
                conflictResolution: conflictResolution
            )
            .map { $0.map(SyncStep.operation) }
    }
}

/// Makes an operation for a file that has the same relative path on both sides.
private func makeFileOperation(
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

/// Makes the list of operations for a two-way sync.
private func planTwoWaySync(
    diff: DirectoryDifference,
    leftPath: String,
    rightPath: String,
    conflictResolution: ConflictResolution
) async -> Result<[FileOperation], DirectorySyncError> {
    let leftToRightOps = diff.onlyInLeft.map {
        makeFileOperation(
            type: .copy,
            relativePath: $0,
            leftBasePath: leftPath,
            rightBasePath: rightPath
        )
    }

    let rightToLeftOps = diff.onlyInRight.map {
        makeFileOperation(
            type: .copy,
            relativePath: $0,
            leftBasePath: rightPath,
            rightBasePath: leftPath
        )
    }

    let conflictResult = await resolveModifiedFiles(
        diff: diff,
        leftPath: leftPath,
        rightPath: rightPath,
        conflictResolution: conflictResolution
    )

    switch conflictResult {
        case .success(let conflictOps):
            return .success(
                (leftToRightOps + rightToLeftOps + conflictOps).sortedByPath())
        case .failure(let error):
            return .failure(error)
    }
}

/// Makes the operations for all files that are different on both sides.
///
/// If the names of a pair are only similar, each side keeps its own name.
private func resolveModifiedFiles(
    diff: DirectoryDifference,
    leftPath: String,
    rightPath: String,
    conflictResolution: ConflictResolution
) async -> Result<[FileOperation], DirectorySyncError> {
    var operations: [FileOperation] = []

    for relativePath in diff.modified {
        let leftFile = joinPath(leftPath, relativePath)
        let rightFile = joinPath(rightPath, diff.rightPath(for: relativePath))

        let result = await resolveConflict(
            relativePath: relativePath,
            leftFile: leftFile,
            rightFile: rightFile,
            resolution: conflictResolution
        )

        switch result {
            case .success(let operation):
                if let operation = operation {
                    operations.append(operation)
                }
            case .failure(let error):
                return .failure(error)
        }
    }

    return .success(operations)
}

/// Makes the operation that keeps the file with the later modification date.
@concurrent
private func resolveConflictByNewest(
    relativePath: String,
    leftFile: String,
    rightFile: String
) async -> Result<FileOperation?, DirectorySyncError> {
    fileAttributes(at: leftFile)
        .flatMap { left in fileAttributes(at: rightFile).map { right in (left, right) } }
        .mapError { .accessDenied("Failed to read file attributes: \($0.localizedDescription)") }
        .map { left, right in
            guard let leftDate = left.modificationDate, let rightDate = right.modificationDate
            else {
                return FileOperation(
                    type: .skip, relativePath: relativePath, left: leftFile, right: rightFile,
                    reason: "changed on both sides, and a modification time is unknown")
            }

            if leftDate > rightDate {
                return FileOperation(
                    type: .update,
                    relativePath: relativePath,
                    left: leftFile,
                    right: rightFile
                )
            } else if rightDate > leftDate {
                return FileOperation(
                    type: .update,
                    relativePath: relativePath,
                    left: rightFile,
                    right: leftFile
                )
            } else {
                // The dates are equal, so there is no newest file
                return FileOperation(
                    type: .skip, relativePath: relativePath, left: leftFile, right: rightFile,
                    reason: "changed on both sides at the same time")
            }
        }
}

/// Makes the operation for one file that is different on both sides.
///
/// - Returns: The operation, or `nil` if the rule is to keep both files.
@concurrent
private func resolveConflict(
    relativePath: String,
    leftFile: String,
    rightFile: String,
    resolution: ConflictResolution
) async -> Result<FileOperation?, DirectorySyncError> {
    switch resolution {
        case .skip:
            return .success(nil)

        case .keepLeft:
            return .success(
                FileOperation(
                    type: .update,
                    relativePath: relativePath,
                    left: leftFile,
                    right: rightFile
                ))

        case .keepRight:
            return .success(
                FileOperation(
                    type: .update,
                    relativePath: relativePath,
                    left: rightFile,
                    right: leftFile
                ))

        case .keepNewest:
            return await resolveConflictByNewest(
                relativePath: relativePath,
                leftFile: leftFile,
                rightFile: rightFile
            )
    }
}

/// Runs the steps and returns a stream of their results.
private func runStream(of steps: [SyncStep]) -> AsyncStream<OperationResult> {
    AsyncStream<OperationResult> { continuation in
        let task = Task {
            await run(steps, with: continuation)
        }
        // If nobody reads the stream any more, the sync must stop
        continuation.onTermination = { termination in
            if case .cancelled = termination {
                task.cancel()
            }
        }
    }
}

/// Runs steps one after another, until the task is canceled.
private func run(
    _ steps: [SyncStep],
    with continuation: AsyncStream<OperationResult>.Continuation
) async {
    defer {
        continuation.finish()
    }

    var cleanFolders: Set<String> = []
    for step in steps {
        if Task.isCancelled {
            return
        }
        // An interrupted sync leaves its temporary file in a folder to which this sync copies again
        for folder in step.changedFolders where cleanFolders.insert(folder).inserted {
            await detached { removeAbandonedFiles(in: folder) }
        }
        switch step {
            case .operation(let operation):
                await detached { run(operation, with: continuation) }
            case .failure(let error):
                continuation.yield(.failure(error))
            case .folderNames(let names, let oldFiles, let directory):
                await detached { renameFolders(names, holdingOnly: oldFiles, in: directory) }
            case .replacement(let replacement):
                let state = await detached { copyNewFile(of: replacement, with: continuation) }
                if Task.isCancelled {
                    return
                }
                await detached { deleteOldFile(of: replacement, after: state, with: continuation) }
            case .blockedReplacements(let replacements, let directory):
                await detached { runBlocked(replacements, in: directory, with: continuation) }
        }
    }
}

/// Runs work in a task that a cancellation does not stop, and waits for it.
private func detached<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
    // A detached task does not inherit task-local values, so pass the switch for clones to it
    let cloning = Cloning.isEnabled
    return await Task.detached { Cloning.$isEnabled.withValue(cloning, operation: work) }.value
}

/// Runs one operation and reports its result.
private func run(
    _ operation: FileOperation,
    with continuation: AsyncStream<OperationResult>.Continuation
) {
    switch operation.type {
        case .copy, .update:
            copyOperation(for: operation, with: continuation)
        case .delete:
            continuation.yield(deleteOperation(for: operation))
        case .info, .skip, .compare:
            continuation.success(operation: operation, bytesTransferred: 0)
    }
}

/// A file to copy.
struct SourceFile {
    /// The path of the file.
    let path: String
    /// The attributes of the file at the start of the copy.
    let attributes: FileAttributes

    /// Reads the attributes of a file.
    static func load(_ path: String) -> Result<SourceFile, FileSystemError> {
        fileAttributes(at: path).map { SourceFile(path: path, attributes: $0) }
    }
}

/// Copies or updates one file, and reports its progress and its result.
///
/// - Returns: `true` if the copy succeeded.
@discardableResult
func copyOperation(
    for operation: FileOperation,
    with continuation: AsyncStream<OperationResult>.Continuation
) -> Bool {
    reportCopy(for: operation, with: continuation) { source, onProgress in
        copyIntoPlace(
            source, to: operation.right,
            replacingFile: operation.type == .update && operation.replacesComparedFile,
            onProgress: onProgress)
    }
}

/// Runs the copy of one file, and reports its progress and its result.
///
/// - Returns: `true` if the copy succeeded.
func reportCopy(
    for operation: FileOperation,
    with continuation: AsyncStream<OperationResult>.Continuation,
    _ copy: (SourceFile, (Int64) -> Void) -> Result<Void, FileSystemError>
) -> Bool {
    guard let left = operation.left else {
        continuation.failure(
            operation: operation,
            error: DirectorySyncError.operationFailed("No left for copy/update operation")
        )
        return false
    }

    return SourceFile.load(left)
        .flatMap { source in
            copy(source) { bytesCopied in
                continuation.success(operation: operation, bytesTransferred: bytesCopied)
            }
            .map { source.attributes.size }
        }
        .match(
            {
                continuation.success(operation: operation, bytesTransferred: $0)
                return true
            },
            {
                continuation.failure(operation: operation, error: $0)
                return false
            }
        )
}

/// Returns the right folders that contain a file with a path from a pattern, in lowercase.
///
/// Such a folder keeps its name as long as the file is in it, so a sync cannot change the letter
/// case of the name.
private func foldersOfNamedFiles(_ diff: DirectoryDifference) -> Set<String> {
    Set(diff.newPaths.keys.flatMap { folders(of: diff.rightPath(for: $0)) }.map(caseFolded))
}

/// Returns a form of a path that is the same for all letter cases.
func caseFolded(_ path: String) -> String {
    path.folding(options: .caseInsensitive, locale: nil)
}

/// Copies a file to its destination, without a risk for a file that already exists there.
///
/// This writes a temporary file beside the destination first. The file moves to the destination
/// only when it is complete, so a copy that fails does not change an existing file. If the volume
/// can clone files and there is no item at the destination, the temporary file is not necessary.
///
/// These rules apply to an item that already exists at the destination:
///
/// - An update replaces the file that was compared.
/// - A copy never replaces a file. On a volume that ignores the letter case, a different file can
///   appear at the path of a copy.
/// - A folder without any files is replaced, also if it contains other folders.
/// - Any other folder, a symbolic link or a special item causes an error.
///
/// - Parameters:
///   - source: The file.
///   - destination: The path of the copy.
///   - replacingFile: Pass `true` for an update.
///   - onProgress: A function that receives the number of copied bytes.
private func copyIntoPlace(
    _ source: SourceFile,
    to destination: String,
    replacingFile: Bool,
    onProgress: (Int64) -> Void
) -> Result<Void, FileSystemError> {
    if itemKind(at: destination) == .folder, holdsOnlyFolders(destination) {
        removeFolders(at: destination)
    }
    let existing = itemKind(at: destination)
    switch existing {
        case nil:
            break
        case .file where replacingFile:
            break
        case .folder:
            return .failure(
                FileSystemError(
                    operation: .copy, path: source.path, destination: destination,
                    reason: .isADirectory)
            )
        case .file, .other:
            return .failure(
                FileSystemError(
                    operation: .copy, path: source.path, destination: destination,
                    reason: .alreadyExists))
    }
    let directory = URL(fileURLWithPath: destination).deletingLastPathComponent()
        .path(percentEncoded: false)
    return createDirectory(at: directory).flatMap { _ in
        if existing == nil, let cloned = cloneItem(at: source.path, to: destination) {
            return cloned
        }
        let withTemporaryFile = temporaryFile(nextTo: destination)
        return withTemporaryFile { temporary in
            copyFile(source, to: temporary, onProgress: onProgress)
                .flatMap { _ in
                    replacingFile
                        ? moveReplacingItem(at: temporary, to: destination)
                        : moveItem(at: temporary, to: destination)
                }
                .flatMap { _ in copyProtection(from: source.path, to: destination) }
        }
    }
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

/// Copies a file with its attributes to a temporary file.
///
/// A large file is cloned, or copied with progress reports. The copy has no lock and no access
/// control list, because it must move to its destination.
func copyFile(
    _ source: SourceFile,
    to destination: String,
    onProgress: (Int64) -> Void
) -> Result<Void, FileSystemError> {
    let copied =
        if source.attributes.size < minSizeToChunk {
            copyItem(source, to: destination)
        } else if let cloned = cloneItem(at: source.path, to: destination) {
            // A clone needs almost no time, so it does not report progress
            cloned
        } else {
            // This copies only the bytes, so copy the attributes afterward
            copyFileWithProgress(
                from: source.path, to: destination, expectedFileSize: source.attributes.size,
                onProgress: onProgress
            )
            .flatMap { _ in copyAttributes(of: source, to: destination) }
        }
    return copied.flatMap { _ in removeProtection(at: destination) }
}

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

/// Copies the bytes of a file and reports the progress at intervals.
///
/// - Parameters:
///   - source: The path of the file.
///   - destination: The path of the copy, which must not exist.
///   - expectedFileSize: The size of the file at the start. The copy fails if the size changes.
///   - onProgress: A function that receives the number of copied bytes.
func copyFileWithProgress(
    from source: String,
    to destination: String,
    expectedFileSize: Int64,
    onProgress: (Int64) -> Void
) -> Result<Void, FileSystemError> {
    var lastReported: Int64 = 0
    return copyFileContents(from: source, to: destination) { copied in
        // The caller reports the final number of bytes
        if copied - lastReported >= minSizeToChunk {
            onProgress(copied)
            lastReported = copied
        }
    }
    .flatMap { copied in
        // The destination is a temporary file, so the error contains only the source
        copied == expectedFileSize
            ? .success(())
            : .failure(
                FileSystemError(
                    operation: .copy, path: source,
                    reason: .other("it changed size while being copied")))
    }
}
