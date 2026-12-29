import FP
import Foundation

/// Compares two directories.
///
/// Two files match if they have the same relative path. If the content of two files that match is
/// different, the file is in ``DirectoryDifference/modified``.
///
/// ```swift
/// switch await directoryDifference(left: "Camera", right: "Backup") {
///     case .success(let difference):
///         print("\(difference.onlyInLeft.count) new files")
///     case .failure(let error):
///         print(error.localizedDescription)
/// }
/// ```
///
/// Two different names also match if the volume uses both for one file, for example because it
/// ignores the letter case. Names that differ only in their Unicode form always match.
///
/// - Parameters:
///   - leftPath: The path of the left directory.
///   - rightPath: The path of the right directory.
///   - recursive: Pass `false` to ignore subdirectories.
///   - includeOnlyInRight: The files to report that exist only in the right directory.
///   - ignore: The rules for the files to ignore. If it is `nil`, the function loads the rules from
///     the `.filesignore` files.
///   - matchPrecision: The minimum similarity of two file names that match, from 0.0 to 1.0. With
///     1.0, only equal names match.
///   - sizeTolerance: The maximum difference in size between two files with similar names, as a
///     part of the smaller size. If it is larger than 0.0, the function does not compare the
///     content of these files. For example, with 0.2 the sizes can differ by 20 percent.
///   - concurrentReads: The maximum number of pairs of files to compare at the same time. A larger
///     number can be faster on a network volume.
///   - patterns: The patterns that make new paths for images, music and videos from their tags. A
///     file with a new path is compared only with the right file at that path.
///   - onTagsRead: A function that receives the progress while the tags are read. This occurs
///     before the comparison.
/// - Returns: The differences, or an error if a directory cannot be read.
public func directoryDifference(
    left leftPath: String,
    right rightPath: String,
    recursive: Bool = true,
    includeOnlyInRight: IncludeOnlyInRight = .all,
    ignore: Ignore? = nil,
    matchPrecision: Double = 1.0,
    sizeTolerance: Double = 0.0,
    concurrentReads: Int = defaultConcurrentReads,
    patterns pathPatterns: PathPatterns = PathPatterns(),
    onTagsRead: TagsReadHandler? = nil
) async -> Result<DirectoryDifference, DirectoryDifferenceError> {
    // At least one read must run
    let concurrentReads = max(1, concurrentReads)

    for path in [leftPath, rightPath] where !directoryExists(at: path) {
        return .failure(.invalidDirectory(path))
    }

    let patterns =
        if let ignore { ignore } else {
            await Ignore.load(leftPath: leftPath, rightPath: rightPath)
        }
    if let error = patterns.errors.first {
        return .failure(.accessDenied(error.localizedDescription))
    }

    do {
        let scanned = try await scanDirectory(
            at: leftPath,
            recursive: recursive,
            ignore: patterns
        )

        // First compare the files with a new path from a pattern, and then all other files
        let newPaths = await pathPatterns.newPaths(
            of: scanned.files, in: absolutePath(leftPath),
            ignoring: { patterns.shouldIgnore($0) }, concurrentReads: concurrentReads,
            onTagsRead: onTagsRead)
        let named = try await namedComparison(
            leftPath: leftPath, rightPath: rightPath, newPaths: newPaths, leftSizes: scanned.sizes,
            ignore: patterns, concurrentReads: concurrentReads)
        let left = scanned.without(named)

        let diff =
            switch includeOnlyInRight {
                case .all:
                    try await fullComparison(
                        leftPath: leftPath,
                        rightPath: rightPath,
                        left: left,
                        named: named,
                        recursive: recursive,
                        ignore: patterns,
                        matchPrecision: matchPrecision,
                        sizeTolerance: sizeTolerance,
                        concurrentReads: concurrentReads
                    )
                case .none:
                    try await optimizedComparison(
                        leftPath: leftPath,
                        rightPath: rightPath,
                        left: left,
                        named: named,
                        recursive: recursive,
                        ignore: patterns,
                        matchPrecision: matchPrecision,
                        sizeTolerance: sizeTolerance,
                        concurrentReads: concurrentReads
                    )
                case .leafFoldersOnly:
                    try await leafFoldersComparison(
                        leftPath: leftPath,
                        rightPath: rightPath,
                        left: left,
                        named: named,
                        ignore: patterns,
                        matchPrecision: matchPrecision,
                        sizeTolerance: sizeTolerance,
                        concurrentReads: concurrentReads
                    )
            }
        let closed = scanned.closed.mapValues {
            SkipReason.closedFolder($0, hasPatterns: !pathPatterns.isEmpty)
        }
        return .success(diff.skipping([], closed).merging(named))
    } catch let error as DirectoryDifferenceError {
        return .failure(error)
    } catch {
        return .failure(.accessDenied(error.localizedDescription))
    }
}

/// The files to report that exist only in the right directory.
public enum IncludeOnlyInRight: Sendable {
    /// Report all files that exist only in the right directory.
    case all
    /// Report no files that exist only in the right directory.
    ///
    /// This is the fastest choice, because the comparison looks only for the left files on the
    /// right side. It does not have to list the whole right directory if only equal names match.
    case none
    /// Report only files in certain folders of the right directory.
    ///
    /// These are the folders that have files but no subfolders in the left directory.
    case leafFoldersOnly
}

/// Compares the left files that have a new path from a pattern with the right files at these paths.
///
/// A pattern can give several left files the same new path. If the right directory has a file at
/// that path, each left file is compared with it. If it has none, only the first left file gets the
/// path. The others are skipped, because their copies replace the first copy.
@concurrent
private func namedComparison(
    leftPath: String,
    rightPath: String,
    newPaths: NewPaths,
    leftSizes: [String: Int64],
    ignore: Ignore,
    concurrentReads: Int
) async throws -> DirectoryDifference {
    guard !newPaths.paths.isEmpty else {
        return DirectoryDifference(
            onlyInLeft: [], onlyInRight: [], common: [], modified: [],
            skipped: Set(newPaths.skipped.keys), skipReasons: newPaths.skipped)
    }
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)
    let ignoresCase = volumeIgnoresCase(at: rightBase)
    // Each group has the left files with the same new path, sorted by their own paths
    let groups = Dictionary(grouping: newPaths.paths.keys) { path in
        let newPath = newPaths.paths[path] ?? path
        return ignoresCase ? caseFolded(newPath) : newPath
    }
    .values.map { $0.sorted() }
    let owners = Dictionary(
        groups.compactMap { group in
            group.first.flatMap { first in newPaths.paths[first].map { ($0, first) } }
        }, uniquingKeysWith: { first, _ in first })
    let found = await checkLeftFilesInRight(
        leftFiles: Set(owners.keys), leftNames: owners, leftPath: leftPath, rightPath: rightPath,
        ignore: ignore,
        leftSizes: owners.compactMapValues { leftSizes[$0] }, concurrentReads: concurrentReads)

    let isMatched = found.matched

    // Compare the other files of each group with the right file at the new path. If there is none,
    // compare them with the first file of the group, which gets the path.
    let others = groups.flatMap { group -> [(path: String, other: String, size: Int64?)] in
        guard let first = group.first, let newPath = newPaths.paths[first] else {
            return []
        }
        let other =
            isMatched.contains(newPath)
            ? (joinPath(rightBase, found.pairs[newPath] ?? newPath), nil)
            : (joinPath(leftBase, first), leftSizes[first])
        return group.dropFirst().map { ($0, other.0, other.1) }
    }
    let compared = ComparedFiles(
        await others.traverseAsync(concurrency: concurrentReads) { path, other, size in
            let isDifferent = filesAreDifferent(
                joinPath(leftBase, path), other, sizes: (leftSizes[path], size))
            return (path, FileStatus(isDifferent: isDifferent), nil)
        }
        .get())

    var onlyInLeft = Set<String>()
    var common = Set<String>()
    var modified = Set<String>()
    var matches: [String: String] = [:]
    var skipped = Set(newPaths.skipped.keys)
    var skipReasons = newPaths.skipped
    for group in groups {
        guard let first = group.first, let newPath = newPaths.paths[first] else {
            continue
        }
        if isMatched.contains(newPath) {
            let rightName = found.pairs[newPath] ?? newPath
            // A pair is also necessary if a file already has the right name but its new path is
            // spelled differently. Without the pair, the right file looks like a separate file.
            for path in group where path != rightName || newPaths.paths[path] != rightName {
                matches[path] = rightName
            }
            for path in group {
                let (files, name) = path == first ? (found, newPath) : (compared, path)
                if let reason = files.unreadable[name] {
                    skipped.insert(path)
                    skipReasons[path] = reason
                } else if files.common.contains(name) {
                    common.insert(path)
                } else {
                    modified.insert(path)
                }
            }
        } else if Set([newPath]).excluding(found.blocked).isEmpty {
            // The right side has an item at this path that is not a file, such as a symbolic link
            skipped.formUnion(group)
        } else {
            onlyInLeft.insert(first)
            for path in group.dropFirst() {
                skipped.insert(path)
                skipReasons[path] =
                    compared.unreadable[path]
                    ?? (compared.modified.contains(path)
                        ? .pathTaken(newPath, by: first) : .sameContent(newPath, as: first))
            }
        }
    }
    return DirectoryDifference(
        onlyInLeft: onlyInLeft, onlyInRight: [], common: common, modified: modified,
        matches: matches, skipped: skipped, skipReasons: skipReasons, newPaths: newPaths.paths)
}

/// Compares two directories and reports all files that exist only on the right side.
///
/// This lists both directories completely. Files with equal names always match. If the precision is
/// less than 1, this looks for similar names among the other files.
@concurrent
func fullComparison(
    leftPath: String,
    rightPath: String,
    left: Scan,
    named: DirectoryDifference,
    recursive: Bool,
    ignore: Ignore,
    matchPrecision: Double,
    sizeTolerance: Double,
    concurrentReads: Int
) async throws -> DirectoryDifference {
    let right = try await scanDirectory(
        at: rightPath, recursive: recursive, ignore: ignore)
    let filesLeft = left.files.clear(of: right.skipped, on: rightPath)
    let filesRight = right.files.subtracting(named.rightFiles)
        .clear(of: left.skipped, on: leftPath)

    let onlyInLeft = filesLeft.subtracting(filesRight)
    let onlyInRight = filesRight.subtracting(filesLeft)
    let forms = otherForms(of: filesLeft, in: filesRight)
    let common = filesLeft.filter(filesRight.contains).subtracting(forms.keys)
    let pairs = namesakes(
        left: onlyInLeft, right: onlyInRight, leftPath: leftPath, rightPath: rightPath
    )
    .merging(forms) { pair, _ in pair }
    let unmatchedLeft = onlyInLeft.subtracting(pairs.keys)
    let unmatchedRight = onlyInRight.subtracting(pairs.values)
    let fuzzyMatches =
        matchPrecision < 1.0
        ? await findFuzzyMatches(
            leftFiles: unmatchedLeft, rightFiles: unmatchedRight, threshold: matchPrecision) : [:]

    let sizes = FileSizes(left: left.sizes, right: right.sizes)
    let exact = await comparePairs(
        common.map { (key: $0, value: $0) } + pairs, leftPath: leftPath, rightPath: rightPath,
        sizes: sizes, concurrentReads: concurrentReads)
    let fuzzy = await comparePairs(
        Array(fuzzyMatches), leftPath: leftPath, rightPath: rightPath,
        sizeTolerance: sizeTolerance, sizes: sizes, concurrentReads: concurrentReads)

    return DirectoryDifference(
        exact.merging(fuzzy),
        onlyInLeft: unmatchedLeft.subtracting(fuzzyMatches.keys),
        onlyInRight: unmatchedRight.subtracting(fuzzyMatches.values),
        matches: pairs.merging(fuzzyMatches) { pair, _ in pair }
    )
    .skipping(left.skipped.union(right.skipped), right.closedReasons)
}
