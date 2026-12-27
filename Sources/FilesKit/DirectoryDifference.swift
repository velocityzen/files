import FP
import Foundation

/// The differences between two directories.
///
/// All paths are relative to their directory. Use `directoryDifference(left:right:)` to compare two
/// directories.
///
/// You can save a difference as JSON and compare it with a later one. See
/// `compareSnapshots(left:right:)`.
public struct DirectoryDifference: Sendable, Codable {
    /// The files that exist only in the left directory.
    public let onlyInLeft: Set<String>
    /// The files that exist only in the right directory.
    public let onlyInRight: Set<String>
    /// The files that are the same in both directories, by their left paths.
    public let common: Set<String>

    /// The files that exist in both directories but have different content, by their left paths.
    public let modified: Set<String>

    /// The right path for each left file whose match has a different name.
    ///
    /// The left paths are also in ``common`` or ``modified``. Two different names can match in
    /// these cases:
    ///
    /// - The names are similar, and the comparison accepts similar names.
    /// - The volume uses both names for one file, such as `a` and `A` if the letter case does not
    ///   matter.
    /// - The names differ only in their Unicode form. For example, "é" can be one scalar, or an "e"
    ///   and an accent.
    /// - A pattern gives the left file a new path.
    public let matches: [String: String]

    /// The items that are not part of the comparison.
    ///
    /// These are items that are not files or folders, such as symbolic links and named pipes, and
    /// folders that cannot be read. If one side has such an item, everything at the same path on
    /// the other side is also not part of the comparison. A sync therefore never replaces or
    /// deletes it.
    ///
    /// This set also contains files for which a pattern gives no usable path. Use
    /// ``skipReason(for:)`` to find the reason for each item.
    public let skipped: Set<String>

    /// The reasons for the items in ``skipped``.
    ///
    /// An item without a reason here is not a file or a folder. ``skipReason(for:)`` returns a
    /// reason for each item.
    public let skipReasons: [String: SkipReason]

    /// The new right path for each left file to which a pattern applies.
    ///
    /// Such a file is compared only with the right file at its new path.
    public let newPaths: [String: String]

    /// A Boolean value that indicates whether the directories have different files.
    ///
    /// Items in ``skipped`` do not count.
    public var hasDifferences: Bool {
        !onlyInLeft.isEmpty || !onlyInRight.isEmpty || !modified.isEmpty
    }

    /// Returns the right path for a left file.
    ///
    /// This is the path of the right file that matches. If there is none, it is the path at which a
    /// sync creates the copy.
    ///
    /// - Parameter leftPath: The path of the file, relative to the left directory.
    public func rightPath(for leftPath: String) -> String {
        matches[leftPath] ?? newPaths[leftPath] ?? leftPath
    }

    /// Returns the reason why an item is not part of the comparison.
    ///
    /// - Parameter path: The relative path of an item in ``skipped``.
    public func skipReason(for path: String) -> SkipReason {
        skipReasons[path] ?? .notFileOrFolder
    }

    /// The keys of the JSON form. Do not change them, because saved files use them.
    private enum CodingKeys: String, CodingKey {
        case onlyInLeft, onlyInRight, common, modified, matches, skipped, skipReasons, newPaths
        case summary
    }

    /// The number of files in each group, which helps people who read the JSON form.
    private struct Summary: Codable {
        let onlyInLeftCount: Int
        let onlyInRightCount: Int
        let modifiedCount: Int
        let commonCount: Int
        let identical: Bool
    }

    /// Creates a difference from its JSON form.
    ///
    /// Files from earlier versions are also valid. They have no matches, reasons or new paths.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let leftArray = try container.decode([String].self, forKey: .onlyInLeft)
        let rightArray = try container.decode([String].self, forKey: .onlyInRight)
        let commonArray = try container.decode([String].self, forKey: .common)
        let modifiedArray = try container.decode([String].self, forKey: .modified)

        self.onlyInLeft = Set(leftArray)
        self.onlyInRight = Set(rightArray)
        self.common = Set(commonArray)
        self.modified = Set(modifiedArray)

        // Files from the first versions have no matches
        self.matches =
            try container.decodeIfPresent([String: String].self, forKey: .matches) ?? [:]
        self.skipped = Set(try container.decodeIfPresent([String].self, forKey: .skipped) ?? [])

        // Files from versions without patterns have no reasons and no new paths
        self.skipReasons =
            try container.decodeIfPresent([String: String].self, forKey: .skipReasons)?
            .mapValues(SkipReason.recorded) ?? [:]
        self.newPaths =
            try container.decodeIfPresent([String: String].self, forKey: .newPaths) ?? [:]

        // The summary is only for people who read the file
        _ = try? container.decodeIfPresent(Summary.self, forKey: .summary)
    }

    /// Writes the JSON form of the difference. The paths are sorted, and there is also a summary.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        try container.encode(Array(onlyInLeft).sorted(), forKey: .onlyInLeft)
        try container.encode(Array(onlyInRight).sorted(), forKey: .onlyInRight)
        try container.encode(Array(common).sorted(), forKey: .common)
        try container.encode(Array(modified).sorted(), forKey: .modified)
        try container.encode(matches, forKey: .matches)
        try container.encode(Array(skipped).sorted(), forKey: .skipped)
        try container.encode(skipReasons.mapValues(\.description), forKey: .skipReasons)
        try container.encode(newPaths, forKey: .newPaths)

        let summary = Summary(
            onlyInLeftCount: onlyInLeft.count,
            onlyInRightCount: onlyInRight.count,
            modifiedCount: modified.count,
            commonCount: common.count,
            identical: !hasDifferences
        )
        try container.encode(summary, forKey: .summary)
    }

    /// Creates a difference from known values.
    ///
    /// - Parameters:
    ///   - onlyInLeft: The files that exist only in the left directory.
    ///   - onlyInRight: The files that exist only in the right directory.
    ///   - common: The files that are the same in both directories.
    ///   - modified: The files that have different content.
    ///   - matches: The right path for each left file whose match has a different name.
    ///   - skipped: The items that are not part of the comparison.
    ///   - skipReasons: The reasons for the items in `skipped`.
    ///   - newPaths: The new right path for each left file to which a pattern applies.
    public init(
        onlyInLeft: Set<String>, onlyInRight: Set<String>, common: Set<String>,
        modified: Set<String>, matches: [String: String] = [:], skipped: Set<String> = [],
        skipReasons: [String: SkipReason] = [:], newPaths: [String: String] = [:]
    ) {
        self.onlyInLeft = onlyInLeft
        self.onlyInRight = onlyInRight
        self.common = common
        self.modified = modified
        self.matches = matches
        self.skipped = skipped
        self.skipReasons = skipReasons
        self.newPaths = newPaths
    }

    /// Returns a combination of two differences that have no file in common.
    fileprivate func merging(_ other: DirectoryDifference) -> DirectoryDifference {
        DirectoryDifference(
            onlyInLeft: onlyInLeft.union(other.onlyInLeft),
            onlyInRight: onlyInRight.union(other.onlyInRight),
            common: common.union(other.common), modified: modified.union(other.modified),
            matches: matches.merging(other.matches) { own, _ in own },
            skipped: skipped.union(other.skipped),
            skipReasons: skipReasons.merging(other.skipReasons) { own, _ in own },
            newPaths: newPaths.merging(other.newPaths) { own, _ in own })
    }

    /// Returns the same difference with more skipped items.
    fileprivate func skipping(
        _ items: Set<String>, _ reasons: [String: SkipReason] = [:]
    ) -> DirectoryDifference {
        DirectoryDifference(
            onlyInLeft: onlyInLeft, onlyInRight: onlyInRight, common: common, modified: modified,
            matches: matches, skipped: skipped.union(items),
            skipReasons: skipReasons.merging(reasons) { own, _ in own }, newPaths: newPaths)
    }
}

/// An error that occurs while two directories are compared.
public enum DirectoryDifferenceError: Error, Sendable, LocalizedError {
    /// There is no directory at this path.
    case invalidDirectory(String)
    /// A directory or a file cannot be read. The text gives the reason.
    case accessDenied(String)

    /// A description of the error for the user.
    public var errorDescription: String? {
        switch self {
            case .invalidDirectory(let path): "Invalid directory: \(path)"
            case .accessDenied(let message): "Access denied: \(message)"
        }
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

    if case .failure(let error) = validateDirectories(leftPath: leftPath, rightPath: rightPath) {
        return .failure(error)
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
            ignoring: { isIgnored($0, by: patterns) }, concurrentReads: concurrentReads,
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
        let whole = closed.isEmpty ? diff : diff.skipping([], closed)
        return .success(
            named.newPaths.isEmpty && named.skipped.isEmpty ? whole : whole.merging(named))
    } catch let error as DirectoryDifferenceError {
        return .failure(error)
    } catch {
        return .failure(.accessDenied(error.localizedDescription))
    }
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
        return ignoresCase ? newPath.folding(options: .caseInsensitive, locale: nil) : newPath
    }
    .values.map { $0.sorted() }
    let owners = Dictionary(
        groups.compactMap { group in
            group.first.flatMap { first in newPaths.paths[first].map { ($0, first) } }
        }, uniquingKeysWith: { first, _ in first })
    let found = try await checkLeftFilesInRight(
        leftFiles: Set(owners.keys), leftNames: owners, leftPath: leftPath, rightPath: rightPath,
        ignore: ignore,
        leftSizes: owners.compactMapValues { leftSizes[$0] }, concurrentReads: concurrentReads)

    // Compare the other files of each group with the right file at the new path. If there is none,
    // compare them with the first file of the group, which gets the path.
    let others = groups.flatMap { group -> [(path: String, other: String, size: Int64?)] in
        guard let first = group.first, let newPath = newPaths.paths[first] else {
            return []
        }
        let other =
            found.common.contains(newPath) || found.modified.contains(newPath)
            ? (joinPath(rightBase, found.pairs[newPath] ?? newPath), nil)
            : (joinPath(leftBase, first), leftSizes[first])
        return group.dropFirst().map { ($0, other.0, other.1) }
    }
    let different = Set(
        try await others.traverseAsync(concurrency: concurrentReads) {
            path, other, size -> Result<String?, FileSystemError> in
            filesAreDifferent(joinPath(leftBase, path), other, sizes: (leftSizes[path], size))
                .map { $0 ? path : nil }
        }
        .get().compactMap(\.self))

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
        if found.common.contains(newPath) || found.modified.contains(newPath) {
            let rightName = found.pairs[newPath] ?? newPath
            // A pair is also necessary if a file already has the right name but its new path is
            // spelled differently. Without the pair, the right file looks like a separate file.
            for path in group where path != rightName || newPaths.paths[path] != rightName {
                matches[path] = rightName
            }
            let same = found.common.contains(newPath) ? group : Array(group.dropFirst())
            common.formUnion(same.filter { !different.contains($0) })
            modified.formUnion(group.filter { !common.contains($0) })
        } else if Set([newPath]).excluding(found.skipped).isEmpty {
            // The right side has an item at this path that is not a file, such as a symbolic link
            skipped.formUnion(group)
        } else {
            onlyInLeft.insert(first)
            for path in group.dropFirst() {
                skipped.insert(path)
                skipReasons[path] =
                    different.contains(path)
                    ? .pathTaken(newPath, by: first) : .sameContent(newPath, as: first)
            }
        }
    }
    return DirectoryDifference(
        onlyInLeft: onlyInLeft, onlyInRight: [], common: common, modified: modified,
        matches: matches, skipped: skipped, skipReasons: skipReasons, newPaths: newPaths.paths)
}

/// Makes sure that both paths are directories.
private func validateDirectories(leftPath: String, rightPath: String) -> Result<
    Void, DirectoryDifferenceError
> {
    guard directoryExists(at: leftPath) else {
        return .failure(.invalidDirectory(leftPath))
    }
    guard directoryExists(at: rightPath) else {
        return .failure(.invalidDirectory(rightPath))
    }
    return .success(())
}

/// Compares two directories and reports all files that exist only on the right side.
///
/// This lists both directories completely.
@concurrent
private func fullComparison(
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

    let diff =
        if matchPrecision >= 1.0 {
            try await exactComparison(
                leftPath: leftPath,
                rightPath: rightPath,
                filesLeft: filesLeft,
                filesRight: filesRight,
                sizes: FileSizes(left: left.sizes, right: right.sizes),
                concurrentReads: concurrentReads
            )
        } else {
            try await fuzzyComparison(
                leftPath: leftPath,
                rightPath: rightPath,
                filesLeft: filesLeft,
                filesRight: filesRight,
                matchPrecision: matchPrecision,
                sizeTolerance: sizeTolerance,
                sizes: FileSizes(left: left.sizes, right: right.sizes),
                concurrentReads: concurrentReads
            )
        }
    return diff.skipping(left.skipped.union(right.skipped), right.closedReasons)
}

/// Compares files that match only if their names are equal.
@concurrent
private func exactComparison(
    leftPath: String,
    rightPath: String,
    filesLeft: Set<String>,
    filesRight: Set<String>,
    sizes: FileSizes,
    concurrentReads: Int
) async throws -> DirectoryDifference {
    let onlyInLeft = filesLeft.subtracting(filesRight)
    let onlyInRight = filesRight.subtracting(filesLeft)
    let forms = otherForms(of: filesLeft, in: filesRight)
    let common = filesLeft.filter(filesRight.contains).subtracting(forms.keys)
    let pairs = namesakes(
        left: onlyInLeft, right: onlyInRight, leftPath: leftPath, rightPath: rightPath
    )
    .merging(forms) { pair, _ in pair }

    let modified = try await findModifiedFiles(
        common: common,
        leftPath: leftPath,
        rightPath: rightPath,
        sizes: sizes,
        concurrentReads: concurrentReads
    )
    let paired = try await classifyFuzzyMatches(
        pairs, leftPath: leftPath, rightPath: rightPath, sizeTolerance: 0, sizes: sizes,
        concurrentReads: concurrentReads)

    return DirectoryDifference(
        onlyInLeft: onlyInLeft.subtracting(pairs.keys),
        onlyInRight: onlyInRight.subtracting(pairs.values),
        common: common.subtracting(modified).union(paired.common),
        modified: modified.union(paired.modified),
        matches: pairs
    )
}

/// Compares files that match if their names are equal or similar.
///
/// Files with equal names always match. This looks for similar names only among the other files.
@concurrent
private func fuzzyComparison(
    leftPath: String,
    rightPath: String,
    filesLeft: Set<String>,
    filesRight: Set<String>,
    matchPrecision: Double,
    sizeTolerance: Double,
    sizes: FileSizes,
    concurrentReads: Int
) async throws -> DirectoryDifference {
    let forms = otherForms(of: filesLeft, in: filesRight)
    let exactCommon = filesLeft.filter(filesRight.contains).subtracting(forms.keys)
    let pairs = namesakes(
        left: filesLeft.subtracting(filesRight), right: filesRight.subtracting(filesLeft),
        leftPath: leftPath, rightPath: rightPath
    ).merging(forms) { pair, _ in pair }
    let unmatchedLeft = filesLeft.subtracting(filesRight).subtracting(pairs.keys)
    let unmatchedRight = filesRight.subtracting(filesLeft).subtracting(pairs.values)

    let fuzzyMatches = await findFuzzyMatches(
        leftFiles: unmatchedLeft,
        rightFiles: unmatchedRight,
        threshold: matchPrecision
    )

    let exactModified = try await findModifiedFiles(
        common: exactCommon,
        leftPath: leftPath,
        rightPath: rightPath,
        sizes: sizes,
        concurrentReads: concurrentReads
    )
    let paired = try await classifyFuzzyMatches(
        pairs, leftPath: leftPath, rightPath: rightPath, sizeTolerance: 0, sizes: sizes,
        concurrentReads: concurrentReads)
    let fuzzy = try await classifyFuzzyMatches(
        fuzzyMatches,
        leftPath: leftPath,
        rightPath: rightPath,
        sizeTolerance: sizeTolerance,
        sizes: sizes,
        concurrentReads: concurrentReads
    )

    return DirectoryDifference(
        onlyInLeft: unmatchedLeft.subtracting(fuzzyMatches.keys),
        onlyInRight: unmatchedRight.subtracting(fuzzyMatches.values),
        common: exactCommon.subtracting(exactModified).union(paired.common).union(fuzzy.common),
        modified: exactModified.union(paired.modified).union(fuzzy.modified),
        matches: pairs.merging(fuzzyMatches) { pair, _ in pair }
    )
}

/// Finds files with different names that a volume treats as the same name, such as `a` and `A`.
///
/// This looks for each left name on the right side, and for each right name on the left side. The
/// file system does the search, so its own rules for letter case and Unicode apply. A file with
/// several names, such as a hard link, is in no pair.
///
/// - Returns: The right path for each left path. A file is in one pair at most.
private func namesakes(left: Set<String>, right: Set<String>, leftPath: String, rightPath: String)
    -> [String: String]
{
    guard !left.isEmpty, !right.isEmpty else {
        return [:]
    }
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)

    func identities(_ files: Set<String>, in base: String) -> [ItemIdentity: String] {
        var found: [ItemIdentity: String] = [:]
        var shared = Set<ItemIdentity>()
        for file in files {
            guard let identity = itemIdentity(at: joinPath(base, file)) else {
                continue
            }
            if found.updateValue(file, forKey: identity) != nil {
                shared.insert(identity)
            }
        }
        return found.filter { !shared.contains($0.key) }
    }

    var pairs: [String: String] = [:]
    var pairedRight = Set<String>()
    // Most names do not exist on the other side. Read the identities of all files of a side only
    // after a search finds the first item.
    var rightIdentities: [ItemIdentity: String]?
    for file in left.sorted() {
        guard let identity = itemIdentity(at: joinPath(rightBase, file)) else {
            continue
        }
        rightIdentities = rightIdentities ?? identities(right, in: rightBase)
        if let match = rightIdentities?[identity], !pairedRight.contains(match) {
            pairs[file] = match
            pairedRight.insert(match)
        }
    }
    var leftIdentities: [ItemIdentity: String]?
    for file in right.sorted() where !pairedRight.contains(file) {
        guard let identity = itemIdentity(at: joinPath(leftBase, file)) else {
            continue
        }
        leftIdentities = leftIdentities ?? identities(left, in: leftBase)
        if let match = leftIdentities?[identity], pairs[match] == nil {
            pairs[match] = file
            pairedRight.insert(file)
        }
    }
    return pairs
}

/// Finds paths that are equal as Swift strings but have a different Unicode form on each side.
///
/// For example, "é" can be one scalar, or an "e" and an accent. Some volumes find a file only by
/// the form in which its name is stored, so the comparison must know both forms.
///
/// - Returns: The right path for each left path.
private func otherForms(of left: Set<String>, in right: Set<String>) -> [String: String] {
    // A name with only ASCII characters has no other form
    let isPlain = { (name: String) in name.utf8.allSatisfy { $0 < 0x80 } }
    let spellings = Dictionary(right.filter { !isPlain($0) }.map { ($0, $0) }) { first, _ in first }
    guard !spellings.isEmpty else {
        return [:]
    }
    var pairs: [String: String] = [:]
    for name in left where !isPlain(name) {
        if let other = spellings[name], !name.unicodeScalars.elementsEqual(other.unicodeScalars) {
            pairs[name] = other
        }
    }
    return pairs
}

/// Compares pairs of files that have different names.
///
/// - Parameters:
///   - fuzzyMatches: The right path for each left path.
///   - leftPath: The path of the left directory.
///   - rightPath: The path of the right directory.
///   - sizeTolerance: The maximum difference in size. With 0, this compares the content.
///   - sizes: The known sizes of the files.
///   - concurrentReads: The maximum number of pairs to compare at the same time.
/// - Returns: The left paths of the pairs that are the same, and of the pairs that are different.
@concurrent
private func classifyFuzzyMatches(
    _ fuzzyMatches: [String: String],
    leftPath: String,
    rightPath: String,
    sizeTolerance: Double,
    sizes: FileSizes,
    concurrentReads: Int
) async throws -> (common: Set<String>, modified: Set<String>) {
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)
    // The tasks receive indexes and not paths, because this is faster for many pairs
    let pairs = Array(fuzzyMatches)
    let differs = try await Array(pairs.indices).traverseAsync(concurrency: concurrentReads) {
        index -> Result<Bool, FileSystemError> in
        let (left, right) = pairs[index]
        let leftFullPath = joinPath(leftBase, left)
        let rightFullPath = joinPath(rightBase, right)
        let known = (sizes.left[left], sizes.right[right])
        return sizeTolerance > 0
            ? filesAreSimilarSize(
                leftFullPath, rightFullPath, tolerance: sizeTolerance, sizes: known
            )
            .map { !$0 }
            : filesAreDifferent(leftFullPath, rightFullPath, sizes: known)
    }
    .get()

    var common = Set<String>()
    var modified = Set<String>()
    for (pair, isDifferent) in zip(pairs, differs) {
        if isDifferent {
            modified.insert(pair.key)
        } else {
            common.insert(pair.key)
        }
    }
    return (common, modified)
}

/// Compares two directories and does not report files that exist only on the right side.
///
/// If only equal names match, this does not list the right directory. It looks for each left file.
@concurrent
private func optimizedComparison(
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
    if matchPrecision >= 1.0 {
        let (common, modified, skipped, pairs) = try await checkLeftFilesInRight(
            leftFiles: left.files,
            leftPath: leftPath,
            rightPath: rightPath,
            ignore: ignore,
            leftSizes: left.sizes,
            concurrentReads: concurrentReads
        )

        return DirectoryDifference(
            onlyInLeft: left.files.subtracting(common).subtracting(modified).excluding(skipped),
            onlyInRight: [],
            common: common,
            modified: modified,
            matches: pairs,
            skipped: left.skipped.union(skipped)
        )
    }

    // To find similar names, the names of all right files are necessary
    let right = try await scanDirectory(
        at: rightPath, recursive: recursive, ignore: ignore)
    let full = try await fuzzyComparison(
        leftPath: leftPath,
        rightPath: rightPath,
        filesLeft: left.files.clear(of: right.skipped, on: rightPath),
        filesRight: right.files.subtracting(named.rightFiles)
            .clear(of: left.skipped, on: leftPath),
        matchPrecision: matchPrecision,
        sizeTolerance: sizeTolerance,
        sizes: FileSizes(left: left.sizes, right: right.sizes),
        concurrentReads: concurrentReads
    )

    return DirectoryDifference(
        onlyInLeft: full.onlyInLeft,
        onlyInRight: [],
        common: full.common,
        modified: full.modified,
        matches: full.matches,
        skipped: left.skipped.union(right.skipped),
        skipReasons: right.closedReasons
    )
}

/// Compares two directories and reports files that exist only on the right side in leaf folders.
///
/// A leaf folder is a folder that has files but no subfolders on the left side.
@concurrent
private func leafFoldersComparison(
    leftPath: String,
    rightPath: String,
    left: Scan,
    named: DirectoryDifference,
    ignore: Ignore,
    matchPrecision: Double,
    sizeTolerance: Double,
    concurrentReads: Int
) async throws -> DirectoryDifference {
    let leftLeafDirs = findLeafDirectoriesFromFiles(left.files.union(named.newPaths.values))
    let rightLeaves = try await scanLeafDirectories(
        at: rightPath,
        leafDirs: leftLeafDirs,
        ignore: ignore
    )
    // The search for each left file finds the other right items that are not files
    let filesLeft = left.files.excluding(rightLeaves.skipped)
    let filesInRightLeaves = rightLeaves.files.subtracting(named.rightFiles)
        .clear(of: left.skipped, on: leftPath)

    // The leaf folders contain only some of the files, so look for each left file first
    let (found, foundModified, skipped, lookedUp) = try await checkLeftFilesInRight(
        leftFiles: filesLeft,
        leftPath: leftPath,
        rightPath: rightPath,
        ignore: ignore,
        leftSizes: left.sizes,
        concurrentReads: concurrentReads
    )
    let sizes = FileSizes(left: left.sizes, right: rightLeaves.sizes)
    // Some volumes find a file only by the Unicode form of its own name. The list of the leaf
    // folders contains this form.
    let forms = otherForms(
        of: filesLeft.subtracting(found).subtracting(foundModified), in: filesInRightLeaves)
    let paired = try await classifyFuzzyMatches(
        forms, leftPath: leftPath, rightPath: rightPath, sizeTolerance: 0, sizes: sizes,
        concurrentReads: concurrentReads)
    let exactSame = found.union(paired.common)
    let exactModified = foundModified.union(paired.modified)
    let pairs = lookedUp.merging(forms) { pair, _ in pair }
    let unmatchedLeft = filesLeft.subtracting(exactSame).subtracting(exactModified).excluding(
        skipped)
    let unmatchedRight = filesInRightLeaves.subtracting(filesLeft).subtracting(pairs.values)

    guard matchPrecision < 1.0 else {
        return DirectoryDifference(
            onlyInLeft: unmatchedLeft,
            onlyInRight: unmatchedRight,
            common: exactSame,
            modified: exactModified,
            matches: pairs,
            skipped: left.skipped.union(rightLeaves.skipped).union(skipped)
        )
    }

    // Look for similar names among the files that have no match
    let fuzzyMatches = await findFuzzyMatches(
        leftFiles: unmatchedLeft,
        rightFiles: unmatchedRight,
        threshold: matchPrecision
    )

    let fuzzy = try await classifyFuzzyMatches(
        fuzzyMatches,
        leftPath: leftPath,
        rightPath: rightPath,
        sizeTolerance: sizeTolerance,
        sizes: sizes,
        concurrentReads: concurrentReads
    )

    return DirectoryDifference(
        onlyInLeft: unmatchedLeft.subtracting(fuzzyMatches.keys),
        onlyInRight: unmatchedRight.subtracting(fuzzyMatches.values),
        common: exactSame.union(fuzzy.common),
        modified: exactModified.union(fuzzy.modified),
        matches: pairs.merging(fuzzyMatches) { pair, _ in pair },
        skipped: left.skipped.union(rightLeaves.skipped).union(skipped)
    )
}

/// Looks for each left file on the right side, without a list of the whole right directory.
///
/// - Parameters:
///   - leftFiles: The paths to look for on the right side.
///   - leftNames: The left path for each path in `leftFiles` that is different on the left side.
///   - leftPath: The path of the left directory.
///   - rightPath: The path of the right directory.
///   - ignore: The rules for the files to ignore.
///   - leftSizes: The known sizes of the left files.
///   - concurrentReads: The maximum number of files to compare at the same time.
/// - Returns: These groups of files:
///   - `common`: The files that are the same on both sides.
///   - `modified`: The files with different content.
///   - `skipped`: The paths at which the right side has an item that is not a file or a folder.
///   - `pairs`: The right path for each file that is spelled differently there.
@concurrent
private func checkLeftFilesInRight(
    leftFiles: Set<String>,
    leftNames: [String: String] = [:],
    leftPath: String,
    rightPath: String,
    ignore: Ignore,
    leftSizes: [String: Int64],
    concurrentReads: Int
) async throws -> (
    common: Set<String>, modified: Set<String>, skipped: Set<String>, pairs: [String: String]
) {
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)
    let canonicalRight = canonicalPath(rightBase)
    let ignoresCase = volumeIgnoresCase(at: rightBase)
    // Do not look inside a symbolic link to a folder, because a full scan does not do so either
    let blocked = otherItems(among: Set(leftFiles.flatMap(folders(of:))), in: rightBase)
    let lookUps = Array(leftFiles.excluding(blocked))
    let listed = await listedRightItems(
        of: lookUps, in: rightBase, canonicalBase: canonicalRight, ignoresCase: ignoresCase,
        concurrentReads: concurrentReads)
    let statuses = try await Array(zip(lookUps, listed)).traverseAsync(
        concurrency: concurrentReads
    ) {
        relativePath, listedItem -> Result<(String, FileStatus, String?), FileSystemError> in
        // A path from the list of a right folder has the same spelling on both sides
        let (spelling, kind) =
            listedItem.map { (relativePath, $0.kind) } ?? lookUp(relativePath, in: rightBase)
        switch kind {
            case .file:
                break
            case .other:
                return .success((relativePath, .skipped, nil))
            case .folder, nil:
                // A right folder does not match a left file
                return .success((relativePath, .onlyInLeft, nil))
        }
        // The name on the right side can have a different letter case or Unicode form. The files
        // then match, unless a rule ignores the right name. A full scan does the same.
        let name =
            listedItem == nil
            ? ownSpelling(
                of: spelling, at: joinPath(rightBase, spelling), in: canonicalRight,
                ignoresCase: ignoresCase)
            : relativePath
        var rightName: String?
        if !name.unicodeScalars.elementsEqual(relativePath.unicodeScalars) {
            if isIgnored(name, by: ignore) {
                return .success((relativePath, .onlyInLeft, nil))
            }
            rightName = name
        }

        return filesAreDifferent(
            joinPath(leftBase, leftNames[relativePath] ?? relativePath),
            joinPath(rightBase, rightName ?? relativePath),
            sizes: (leftSizes[relativePath], listedItem?.size)
        )
        .map { isDifferent in (relativePath, isDifferent ? .modified : .same, rightName) }
    }
    .get()

    var common = Set<String>()
    var modified = Set<String>()
    var skipped = blocked
    var pairs: [String: String] = [:]
    for (file, status, rightName) in statuses {
        switch status {
            case .same:
                common.insert(file)
            case .modified:
                modified.insert(file)
            case .skipped:
                skipped.insert(file)
            case .onlyInLeft:
                // The caller finds these files, because they are in no other group
                break
        }
        pairs[file] = rightName
    }
    return (common, modified, skipped, pairs)
}

/// The minimum number of files in a folder for which it is faster to list the folder.
///
/// For fewer files, it is faster to look for each file.
private let fewestFilesToList = 2

/// Finds right items with a list of each folder, which is faster than a search for each path.
///
/// An item is in the result only if its folder and its name have the same bytes on both sides. The
/// caller must look for each other path separately. This also stops early in a very large folder,
/// so that the list never takes more time than the separate searches.
///
/// To save memory and time, this compares hashes of the paths first. It compares the bytes only if
/// the hashes are equal.
///
/// - Parameters:
///   - paths: The relative paths to look for.
///   - base: The path of the right directory.
///   - canonicalBase: The path of the right directory without symbolic links.
///   - ignoresCase: Pass `true` if the volume ignores the letter case of names.
///   - concurrentReads: The maximum number of folders to list at the same time.
/// - Returns: The item for each path in `paths`, in the same order, or `nil` if it is not known.
@concurrent
private func listedRightItems(
    of paths: [String], in base: String, canonicalBase: String?, ignoresCase: Bool,
    concurrentReads: Int
) async -> [ListedItem?] {
    guard !paths.isEmpty else {
        return []
    }
    // Sort by the hash of the folder and then by the hash of the name, so that the paths of one
    // folder are together. Two folders with the same hash are in one run. This is safe, because the
    // bytes of the folder are compared later.
    let keys = paths.indices.map { index in
        let (folder, name) = folderAndName(of: paths[index])
        return ListedKey(folderHash: byteHash(folder), nameHash: byteHash(name), index: index)
    }
    .sorted {
        ($0.folderHash, $0.nameHash, $0.index) < ($1.folderHash, $1.nameHash, $1.index)
    }
    var runs: [Range<Int>] = []
    var start = 0
    for end in 1...keys.count
    where end == keys.count || keys[end].folderHash != keys[start].folderHash {
        if end - start >= fewestFilesToList {
            runs.append(start..<end)
        }
        start = end
    }

    let listings = await runs.traverseAsync(concurrency: concurrentReads) {
        run -> [(index: Int, item: ListedItem)] in
        let folder = folderAndName(of: paths[keys[run.lowerBound].index]).folder
        let relativeFolder = String(Substring(folder))
        let path = relativeFolder.isEmpty ? base : joinPath(base, relativeFolder)
        // If the folder is spelled differently on the right side, all its files are too
        guard
            relativeFolder.isEmpty
                || itemKind(at: path) == .folder
                    && ownSpelling(
                        of: relativeFolder, at: path, in: canonicalBase, ignoresCase: ignoresCase
                    ).unicodeScalars.elementsEqual(relativeFolder.unicodeScalars)
        else {
            return []
        }
        var found: [(index: Int, item: ListedItem)] = []
        var read = 0
        let limit = max(1024, 64 * run.count)
        // A buffer is faster here than the array, which the closure retains for each access
        keys.withUnsafeBufferPointer { keys in
            _ = listItems(in: path) { name, kind, size in
                read += 1
                if let kind {
                    let hash = byteHash(name)
                    var low = run.lowerBound
                    var high = run.upperBound
                    while low < high {
                        let middle = (low + high) / 2
                        if keys[middle].nameHash < hash {
                            low = middle + 1
                        } else {
                            high = middle
                        }
                    }
                    while low < run.upperBound, keys[low].nameHash == hash {
                        let index = keys[low].index
                        let parts = folderAndName(of: paths[index])
                        if parts.name.elementsEqual(name), parts.folder.elementsEqual(folder) {
                            found.append((index, ListedItem(kind: kind, size: size)))
                        }
                        low += 1
                    }
                }
                return found.count < run.count && read < limit
            }
        }
        return found
    }
    .get()

    var items = [ListedItem?](repeating: nil, count: paths.count)
    for (index, item) in listings.joined() {
        items[index] = item
    }
    return items
}

/// An item from the list of a right folder.
private struct ListedItem: Sendable {
    let kind: ItemKind
    /// The size of a file, or `nil` if the system does not report it in a list.
    let size: Int64?
}

/// The hashes of a path, with the index of the path.
///
/// This has no string, so it is fast to sort and to copy.
private struct ListedKey: Sendable {
    let folderHash: UInt64
    let nameHash: UInt64
    let index: Int
}

/// Splits a path at its last slash into the bytes of the folder and the bytes of the name.
///
/// Bytes are necessary here, because two Swift strings with different Unicode forms are equal.
private func folderAndName(of path: String) -> (
    folder: Substring.UTF8View, name: Substring.UTF8View
) {
    let utf8 = path.utf8
    guard let slash = utf8.lastIndex(of: UInt8(ascii: "/")) else {
        return (utf8.prefix(0), utf8[...])
    }
    return (utf8[..<slash], utf8[utf8.index(after: slash)...])
}

/// Returns the FNV-1a hash of bytes.
func byteHash(_ bytes: some Sequence<UInt8>) -> UInt64 {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in bytes {
        hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
    }
    return hash
}

/// Looks for the right item of a left path.
///
/// If the volume does not find the path, this also tries the other Unicode forms of the path. This
/// is necessary on Linux, where a volume finds a file only by the form of its own name. It does not
/// follow a symbolic link to a folder.
///
/// - Returns: The spelling with which the item was found, and the kind of the item, or `nil` if
///   there is none.
private func lookUp(_ relativePath: String, in base: String) -> (spelling: String, kind: ItemKind?)
{
    let kind = itemKind(at: joinPath(base, relativePath))
    guard kind == nil, !isASCII(relativePath) else {
        return (relativePath, kind)
    }
    let forms = [
        relativePath.precomposedStringWithCanonicalMapping,
        relativePath.decomposedStringWithCanonicalMapping,
    ]
    for form in forms where !form.unicodeScalars.elementsEqual(relativePath.unicodeScalars) {
        guard folders(of: form).allSatisfy({ itemKind(at: joinPath(base, $0)) == .folder }) else {
            continue
        }
        if let found = itemKind(at: joinPath(base, form)) {
            return (form, found)
        }
    }
    return (relativePath, nil)
}

/// Returns the relative path of a right item with the names that are stored on the volume.
///
/// The stored names can differ from the names that found the item in letter case or Unicode form.
/// Only macOS can report them. On Linux, this returns `spelling`.
private func ownSpelling(
    of spelling: String, at path: String, in canonicalBase: String?, ignoresCase: Bool
) -> String {
    #if canImport(Darwin)
    if ignoresCase || !isASCII(spelling), let own = ownName(of: path, in: canonicalBase) {
        return own
    }
    #endif
    return spelling
}

/// Returns `true` if a path has only ASCII characters.
private func isASCII(_ path: String) -> Bool {
    path.utf8.allSatisfy { $0 < 0x80 }
}

/// Returns `true` if the volume of a folder ignores the letter case of names.
///
/// This is usual on macOS. On Linux, the result is always `false`.
private func volumeIgnoresCase(at path: String) -> Bool {
    #if canImport(Darwin)
    return pathconf(path, _PC_CASE_SENSITIVE) != 1
    #else
    return false
    #endif
}

/// Returns the relative path of an item with the names that are stored on the volume.
///
/// The result is `nil` if the item is not in the folder or does not exist.
private func ownName(of path: String, in canonicalBase: String?) -> String? {
    guard let canonicalBase, let canonical = canonicalPath(path),
        canonical.hasPrefix(canonicalBase + "/")
    else {
        return nil
    }
    return String(canonical.dropFirst(canonicalBase.count + 1))
}

/// Returns `true` if a rule ignores a file or one of its folders.
private func isIgnored(_ relativePath: String, by ignore: Ignore) -> Bool {
    folders(of: relativePath).contains { ignore.shouldIgnore($0, isDirectory: true) }
        || ignore.shouldIgnore(relativePath, isDirectory: false)
}

/// The result of the search for a left file on the right side.
private enum FileStatus {
    case same
    case modified
    case onlyInLeft
    case skipped
}

/// Returns all parent folders of a relative path.
///
/// For example, `a/b/c.txt` gives `a` and `a/b`.
func folders(of path: String) -> [String] {
    var folders: [String] = []
    var index = path.startIndex
    while let slash = path[index...].firstIndex(of: "/") {
        folders.append(String(path[..<slash]))
        index = path.index(after: slash)
    }
    return folders
}

/// Returns the paths of items that are not files or folders, such as symbolic links.
private func otherItems(among paths: Set<String>, in base: String) -> Set<String> {
    paths.filter { itemKind(at: joinPath(base, $0)) == .other }
}

/// The content of a directory. All paths are relative to it.
struct Scan {
    var files = Set<String>()
    /// The items that are not part of the comparison, such as symbolic links.
    var skipped = Set<String>()
    /// The folders that cannot be listed, each with the reason.
    ///
    /// They are also in ``skipped``. The comparison must not treat such a folder as empty, because
    /// a sync with deletions then deletes the files on the other side.
    var closed: [String: String] = [:]
    /// The sizes of the files, so that the comparison does not have to read them again.
    var sizes: [String: Int64] = [:]

    /// The reasons for the folders on the right side that cannot be listed.
    var closedReasons: [String: SkipReason] {
        closed.mapValues { .closedFolder($0, hasPatterns: false) }
    }

    /// Returns the scan without the files that have a new path from a pattern.
    func without(_ named: DirectoryDifference) -> Scan {
        guard !named.newPaths.isEmpty || !named.skipped.isEmpty else {
            return self
        }
        var scan = self
        scan.files = files.filter { named.newPaths[$0] == nil && !named.skipped.contains($0) }
        return scan
    }
}

extension DirectoryDifference {
    /// The right files that match a left file.
    var rightFiles: [String] {
        common.union(modified).map(rightPath(for:))
    }
}

/// The known sizes of the files on both sides, by their relative paths.
private struct FileSizes: Sendable {
    var left: [String: Int64] = [:]
    var right: [String: Int64] = [:]
}

extension Set<String> {
    /// Returns the paths that are not at or inside a skipped item of the other side.
    ///
    /// An item can have a different spelling on the other side, so this also asks the volume there.
    ///
    /// - Parameters:
    ///   - skipped: The relative paths of the skipped items.
    ///   - otherSide: The path of the directory that contains these items.
    fileprivate func clear(of skipped: Set<String>, on otherSide: String) -> Set<String> {
        let paths = excluding(skipped)
        guard !skipped.isEmpty else {
            return paths
        }
        // Only the volume knows whether two spellings are the same item. Ask it only about paths
        // that are equal without their letter case and Unicode form, because this is slow.
        let folded = Set(skipped.map(Self.folded))
        let candidates = paths.filter { path in
            (folders(of: path) + [path]).contains { folded.contains(Self.folded($0)) }
        }
        guard !candidates.isEmpty else {
            return paths
        }
        let base = absolutePath(otherSide)
        let among = Set(candidates.flatMap { folders(of: $0) + [$0] })
        // `otherItems` does not find folders that cannot be listed, so compare the identities too
        let items = Set<ItemIdentity>(skipped.compactMap { itemIdentity(at: joinPath(base, $0)) })
        let named = among.filter { path in
            itemIdentity(at: joinPath(base, path)).map(items.contains) ?? false
        }
        return paths.excluding(otherItems(among: among, in: base).union(named))
    }

    /// Returns a form of a path that is the same for all letter cases.
    ///
    /// Swift strings with different Unicode forms are already equal.
    private static func folded(_ path: String) -> String {
        path.folding(options: .caseInsensitive, locale: nil)
    }

    /// Returns the paths that are not at or inside one of the skipped paths.
    fileprivate func excluding(_ skipped: Set<String>) -> Set<String> {
        guard !skipped.isEmpty else {
            return self
        }
        return filter { path in
            var folder = Substring(path)
            while true {
                if skipped.contains(String(folder)) {
                    return false
                }
                guard let slash = folder.lastIndex(of: "/") else {
                    return true
                }
                folder = folder[..<slash]
            }
        }
    }
}

/// Finds the folders that have files but no subfolders, from the paths of all files.
private func findLeafDirectoriesFromFiles(_ files: Set<String>) -> Set<String> {
    var allDirectories = Set<String>()
    var directoriesWithSubdirs = Set<String>()

    for filePath in files {
        let components = (filePath as NSString).pathComponents

        // The last component is the name of the file
        for i in 0..<(components.count - 1) {
            let dirPath = components[0...i].joined(separator: "/")
            if !dirPath.isEmpty && dirPath != "." {
                allDirectories.insert(dirPath)

                if i > 0 {
                    let parentPath = components[0..<i].joined(separator: "/")
                    if !parentPath.isEmpty && parentPath != "." {
                        directoriesWithSubdirs.insert(parentPath)
                    }
                }
            }
        }
    }

    return allDirectories.subtracting(directoriesWithSubdirs)
}

/// Lists only the files that are directly in the given folders.
///
/// - Parameters:
///   - path: The path of the right directory.
///   - leafDirs: The relative paths of the folders.
///   - ignore: The rules for the files to ignore.
@concurrent
private func scanLeafDirectories(
    at path: String,
    leafDirs: Set<String>,
    ignore: Ignore
) async throws -> Scan {
    try await Task.detached {
        let baseURL = URL(fileURLWithPath: path)
        let root = ScanRoot(baseURL)

        // Do not look inside a symbolic link, because a full scan does not do so either
        var scan = Scan()
        scan.skipped = otherItems(
            among: Set(leafDirs.flatMap { folders(of: $0) + [$0] }),
            in: baseURL.path(percentEncoded: false))

        for leafDir in leafDirs.excluding(scan.skipped) {
            let leafURL = baseURL.appendingPathComponent(leafDir)

            guard
                case .success(let enumerator) = directoryEnumerator(
                    at: leafURL,
                    includingPropertiesForKeys: Array(scannedKeys),
                    options: [.skipsSubdirectoryDescendants]
                )
            else {
                continue
            }

            while let fileURL = enumerator.nextObject() as? URL {
                let resourceValues = try fileURL.resourceValues(forKeys: scannedKeys)
                if resourceValues.isDirectory == true {
                    continue
                }

                // The rules must see the names of the right side, which can have a different
                // spelling than on the left side. A full scan does the same.
                let relativePath = root.relativePath(of: fileURL)
                if isIgnored(relativePath, by: ignore) {
                    continue
                }
                if resourceValues.isRegularFile == true {
                    scan.files.insert(relativePath)
                    scan.sizes[relativePath] = resourceValues.fileSize.map(Int64.init)
                } else {
                    scan.skipped.insert(relativePath)
                }
            }
        }

        return scan
    }.value
}

/// The attributes to read for each item in a directory.
///
/// This is one constant, because a new set for each item is slow.
private let scannedKeys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]

/// Lists all files in a directory.
///
/// - Parameters:
///   - path: The path of the directory.
///   - recursive: Pass `true` to include subdirectories.
///   - ignore: The rules for the files to ignore.
/// - Throws: ``DirectoryDifferenceError`` if the directory itself cannot be listed. A subdirectory
///   that cannot be listed is not an error. It is in ``Scan/closed``.
@concurrent
func scanDirectory(at path: String, recursive: Bool, ignore: Ignore)
    async throws -> Scan
{
    let baseURL = URL(fileURLWithPath: path)

    return try await Task.detached {
        var failures: [(url: URL, problem: String)] = []
        let enumerator = try directoryEnumerator(
            at: baseURL,
            includingPropertiesForKeys: Array(scannedKeys),
            options: recursive ? [] : [.skipsSubdirectoryDescendants],
            onError: { failures.append(($0, readingProblem($1))) }
        )
        .mapError { _ in DirectoryDifferenceError.accessDenied(path) }
        .get()

        let root = ScanRoot(baseURL)
        var scan = Scan()

        while let fileURL = enumerator.nextObject() as? URL {
            let resourceValues = try fileURL.resourceValues(forKeys: scannedKeys)
            let relativePath = root.relativePath(of: fileURL)

            if resourceValues.isDirectory == true {
                // As with a .gitignore file, everything in an ignored directory is also ignored
                if ignore.shouldIgnore(relativePath, isDirectory: true) {
                    enumerator.skipDescendants()
                }
            } else if ignore.shouldIgnore(relativePath, isDirectory: false) {
                continue
            } else if resourceValues.isRegularFile == true {
                scan.files.insert(relativePath)
                scan.sizes[relativePath] = resourceValues.fileSize.map(Int64.init)
            } else {
                // A symbolic link or a named pipe. A read of a named pipe can wait forever.
                scan.skipped.insert(relativePath)
            }
        }

        for (url, problem) in failures {
            // A volume can disappear while the scan runs
            guard !root.isRoot(url) else {
                throw DirectoryDifferenceError.accessDenied(
                    "\(path) cannot be listed: \(problem)")
            }
            scan.closed[root.relativePath(of: url)] = problem
        }
        if !scan.closed.isEmpty {
            // The scan can find some files of a folder before the error occurs, so remove them
            scan.skipped.formUnion(scan.closed.keys)
            scan.files = scan.files.excluding(Set(scan.closed.keys))
        }
        return scan
    }.value
}

/// Returns the standardized path of a URL, without a slash at the end.
private func standardizedPath(of url: URL) -> String {
    var path = url.standardizedFileURL.path(percentEncoded: false)
    if path.hasSuffix("/") {
        path = String(path.dropLast())
    }
    return path
}

/// The directory at which a scan starts. It makes the relative paths of the items.
private struct ScanRoot {
    /// The possible starts of the path of an item, each with a slash at the end.
    ///
    /// The enumerator on macOS uses the path without symbolic links. On other platforms, it uses
    /// the path that it was given.
    let prefixes: [String]
    let standardizedPath: String

    init(_ url: URL) {
        let path = url.path(percentEncoded: false)
        self.prefixes = [canonicalPath(path), path].compactMap(\.self)
            .map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        self.standardizedPath = FilesKit.standardizedPath(of: url)
    }

    /// Returns `true` if the URL is the directory itself.
    func isRoot(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        return prefixes.contains(path.hasSuffix("/") ? path : path + "/")
            || FilesKit.standardizedPath(of: url) == standardizedPath
    }

    /// Returns the path of an item, relative to the directory.
    ///
    /// This removes the start of the path as text. It standardizes the URL only if the path has no
    /// known start, because this reads the disk twice for each item.
    func relativePath(of url: URL) -> String {
        let path = url.path(percentEncoded: false)
        // A loop is faster here than a closure, which retains `path` for each item
        for prefix in prefixes where path.hasPrefix(prefix) {
            // The URL of a directory has a slash at the end
            let relative = path.dropFirst(prefix.count)
            return String(relative.hasSuffix("/") ? relative.dropLast() : relative)
        }

        let standardized = FilesKit.standardizedPath(of: url)
        if standardized.hasPrefix(standardizedPath + "/") {
            return String(standardized.dropFirst(standardizedPath.count + 1))
        }
        return url.lastPathComponent
    }
}

/// Finds the files that have different content on both sides.
///
/// - Parameters:
///   - common: The relative paths of files that exist on both sides.
///   - leftPath: The path of the left directory.
///   - rightPath: The path of the right directory.
///   - sizes: The known sizes of the files.
///   - concurrentReads: The maximum number of files to compare at the same time.
@concurrent
private func findModifiedFiles(
    common: Set<String>,
    leftPath: String,
    rightPath: String,
    sizes: FileSizes,
    concurrentReads: Int
) async throws -> Set<String> {
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)
    let modified = try await Array(common).traverseAsync(concurrency: concurrentReads) {
        relativePath in
        filesAreDifferent(
            joinPath(leftBase, relativePath), joinPath(rightBase, relativePath),
            sizes: (sizes.left[relativePath], sizes.right[relativePath])
        )
        .map { isDifferent in isDifferent ? relativePath : nil }
    }
    .get()
    return Set(modified.compactMap(\.self))
}

/// The default number of pairs of files to compare at the same time.
///
/// This is a good value for an SSD, where more reads at the same time are not faster. On a network
/// volume, a larger number can be faster, because each read waits for the server.
public let defaultConcurrentReads = 4

/// Returns `true` if two files have different content.
///
/// This compares the sizes first and reads the files only if the sizes are equal. It blocks the
/// thread, so call it only from `@concurrent` code.
///
/// - Parameters:
///   - path1: The path of the first file.
///   - path2: The path of the second file.
///   - sizes: The sizes of the files, if they are known.
private func filesAreDifferent(
    _ path1: String, _ path2: String, sizes: (Int64?, Int64?) = (nil, nil)
) -> Result<Bool, FileSystemError> {
    flatten(fileSize(at: path1, known: sizes.0), fileSize(at: path2, known: sizes.1))
        .flatMap { left, right in
            left != right
                ? .success(true) : fileContentsEqual(path1, path2).map { equal in !equal }
        }
}

/// Returns the known size of a file, or reads it if it is not known.
private func fileSize(at path: String, known: Int64?) -> Result<Int64, FileSystemError> {
    known.map { .success($0) } ?? fileAttributes(at: path).map(\.size)
}

/// Returns `true` if the difference in size between two files is within the tolerance.
///
/// - Parameters:
///   - left: The path of the first file.
///   - right: The path of the second file.
///   - tolerance: The maximum difference, as a part of the smaller size.
///   - sizes: The sizes of the files, if they are known.
private func filesAreSimilarSize(
    _ left: String,
    _ right: String,
    tolerance: Double,
    sizes: (Int64?, Int64?) = (nil, nil)
) -> Result<Bool, FileSystemError> {
    flatten(fileSize(at: left, known: sizes.0), fileSize(at: right, known: sizes.1))
        .map { left, right in
            if left == 0 && right == 0 {
                return true
            }

            // This rounds only once, so the result is equal to the number that the user typed for
            // the same ratio, such as 0.57 for 100 and 157 bytes. `100 * 0.57` is not exact. It
            // gives 56.99999999999999.
            return Double(max(left, right) - min(left, right)) / Double(min(left, right))
                <= tolerance
        }
}

// MARK: - JSON Comparison

/// Compares two saved differences, to show what changed between two comparisons.
///
/// Each file contains the JSON form of a ``DirectoryDifference``. In the result, a file is
/// ``DirectoryDifference/modified`` if it is in a different group in each comparison. For example,
/// a file that was only in the left directory can later be in both directories.
///
/// - Parameters:
///   - leftPath: The path of the first JSON file.
///   - rightPath: The path of the second JSON file.
/// - Returns: The differences between the two comparisons.
/// - Throws: ``DirectoryDifferenceError`` if a file cannot be read or is not valid.
public func compareSnapshots(
    left leftPath: String,
    right rightPath: String
) async throws -> DirectoryDifference {
    async let leftDiff = try loadJSONFile(at: leftPath)
    async let rightDiff = try loadJSONFile(at: rightPath)

    return try await compareDirectoryDifferences(left: leftDiff, right: rightDiff)
}

/// Reads a difference from its JSON form.
///
/// - Parameter path: The path of the JSON file.
/// - Throws: ``DirectoryDifferenceError`` if the file cannot be read or is not valid.
@concurrent
private func loadJSONFile(at path: String) async throws -> DirectoryDifference {
    try await Task.detached {
        guard fileExists(at: path) else {
            throw DirectoryDifferenceError.invalidDirectory(path)
        }

        let data = try fileContents(at: path)
            .mapError { DirectoryDifferenceError.accessDenied($0.localizedDescription) }
            .get()

        let decoder = JSONDecoder()
        do {
            return try decoder.decode(DirectoryDifference.self, from: data)
        } catch {
            throw DirectoryDifferenceError.accessDenied(
                "Could not decode JSON from \(path): \(error)")
        }
    }.value
}

/// Compares two differences and finds the files that moved from one group to another.
private func compareDirectoryDifferences(
    left: DirectoryDifference,
    right: DirectoryDifference
) -> DirectoryDifference {
    let leftAllFiles = left.onlyInLeft
        .union(left.onlyInRight)
        .union(left.common)
        .union(left.modified)

    let rightAllFiles = right.onlyInLeft
        .union(right.onlyInRight)
        .union(right.common)
        .union(right.modified)

    let onlyInLeft = leftAllFiles.subtracting(rightAllFiles)
    let onlyInRight = rightAllFiles.subtracting(leftAllFiles)
    let commonFiles = leftAllFiles.intersection(rightAllFiles)

    var modified = Set<String>()
    var unchanged = Set<String>()

    for file in commonFiles {
        let leftStatus = snapshotStatus(in: left, file: file)
        let rightStatus = snapshotStatus(in: right, file: file)

        if leftStatus != rightStatus {
            modified.insert(file)
        } else {
            unchanged.insert(file)
        }
    }

    return DirectoryDifference(
        onlyInLeft: onlyInLeft,
        onlyInRight: onlyInRight,
        common: unchanged,
        modified: modified
    )
}

/// Returns the name of the group that contains a file.
private func snapshotStatus(in diff: DirectoryDifference, file: String) -> String {
    if diff.onlyInLeft.contains(file) {
        return "onlyInLeft"
    } else if diff.onlyInRight.contains(file) {
        return "onlyInRight"
    } else if diff.modified.contains(file) {
        return "modified"
    } else if diff.common.contains(file) {
        return "common"
    }
    return "unknown"
}

// MARK: - Fuzzy Matching

/// Finds pairs of files with similar names.
///
/// This compares each left name with each right name, without the folders. The most similar pairs
/// are used first, and each file is in one pair at most. If two pairs have the same similarity,
/// this prefers files in the same folder, and then the first paths in alphabetical order. The
/// result is therefore always the same for the same files.
///
/// - Parameters:
///   - leftFiles: The relative paths of the left files.
///   - rightFiles: The relative paths of the right files.
///   - threshold: The minimum similarity of two names, from 0.0 to 1.0.
///   - pairsPerTask: The approximate number of pairs that one task compares. If there are more
///     pairs, several tasks run at the same time.
/// - Returns: The right path for each left path that has a pair.
internal func findFuzzyMatches(
    leftFiles: Set<String>,
    rightFiles: Set<String>,
    threshold: Double,
    pairsPerTask: Int = 20_000
) async -> [String: String] {
    guard !leftFiles.isEmpty, !rightFiles.isEmpty else {
        return [:]
    }
    let names = FuzzyNames(
        left: leftFiles.sorted(), right: rightFiles.sorted(), threshold: threshold)

    let rowsPerTask = max(1, pairsPerTask / names.rightCount)
    var candidates: [FuzzyCandidate]
    if rowsPerTask >= names.leftCount {
        candidates = names.candidates(forLeft: 0..<names.leftCount)
    } else {
        candidates = await withTaskGroup(of: [FuzzyCandidate].self) { group in
            for start in stride(from: 0, to: names.leftCount, by: rowsPerTask) {
                let rows = start..<min(start + rowsPerTask, names.leftCount)
                group.addTask { names.candidates(forLeft: rows) }
            }
            var all: [FuzzyCandidate] = []
            for await part in group {
                all += part
            }
            return all
        }
    }

    // The paths are sorted, so the order of the indexes is the order of the paths
    candidates.sort { a, b in
        if a.similarity != b.similarity { return a.similarity > b.similarity }
        if a.sameDirectory != b.sameDirectory { return a.sameDirectory }
        if a.left != b.left { return a.left < b.left }
        return a.right < b.right
    }

    var matches: [String: String] = [:]
    var usedRight = Set<Int>()
    for candidate in candidates
    where matches[names.paths[candidate.left]] == nil && !usedRight.contains(candidate.right) {
        matches[names.paths[candidate.left]] = names.paths[candidate.right]
        usedRight.insert(candidate.right)
    }

    return matches
}

/// A pair of names that are similar enough, by their indexes in ``FuzzyNames``.
private struct FuzzyCandidate: Sendable {
    let left: Int
    let right: Int
    let similarity: Double
    let sameDirectory: Bool
}

/// File names in a form that is fast to compare.
///
/// Each different character has a number, because numbers are faster to compare than characters.
/// All names are in one array of numbers, so a comparison does not have to copy them.
private struct FuzzyNames: Sendable {
    /// The sorted left paths, and then the sorted right paths.
    let paths: [String]
    /// The folder of each path.
    let directories: [Substring]
    /// The index in ``codes`` at which each name starts.
    let starts: [Int]
    /// The number of characters in each name.
    let lengths: [Int]
    /// The characters of all names, each as a number.
    let codes: [Int32]
    /// The number of different characters. All codes are less than this.
    let characterCount: Int
    /// The character counts of each name. With them, most pairs need no exact distance.
    let counts: [CharacterCounts]
    let leftCount: Int
    var rightCount: Int { paths.count - leftCount }
    /// The maximum number of edits, for each length of the longer name in a pair.
    let limits: [Int]
    /// The indexes of the right names. The shortest name comes first.
    let rightByLength: [Int]
    /// The range in ``rightByLength`` for each length of a name.
    let lengthRuns: [(length: Int, range: Range<Int>)]

    /// Prepares the names for the comparison.
    ///
    /// This splits each path at its last slash, and looks at Unicode scalars to find it. A slash
    /// and an accent after it are one `Character`.
    ///
    /// - Parameters:
    ///   - left: The sorted left paths.
    ///   - right: The sorted right paths.
    ///   - threshold: The minimum similarity of two names.
    init(left: [String], right: [String], threshold: Double) {
        paths = left + right
        leftCount = left.count
        var directories: [Substring] = []
        var starts: [Int] = []
        var lengths: [Int] = []
        var codes: [Int32] = []
        var numbers: [Character: Int32] = [:]
        for path in paths {
            let scalars = path.unicodeScalars
            let name: String
            if let slash = scalars.lastIndex(of: "/") {
                directories.append(Substring(scalars[..<slash]))
                name = String(scalars[scalars.index(after: slash)...])
            } else {
                directories.append("")
                name = path
            }
            starts.append(codes.count)
            for character in name {
                if let number = numbers[character] {
                    codes.append(number)
                } else {
                    let number = Int32(numbers.count)
                    numbers[character] = number
                    codes.append(number)
                }
            }
            lengths.append(codes.count - starts[starts.count - 1])
        }
        self.directories = directories
        self.starts = starts
        self.lengths = lengths
        self.codes = codes
        characterCount = numbers.count
        counts = zip(starts, lengths).map { start, length in
            CharacterCounts(codes[start..<start + length])
        }
        limits = editLimits(upTo: lengths.max() ?? 0, threshold: threshold)

        let byLength = (left.count..<paths.count).sorted { lengths[$0] < lengths[$1] }
        var runs: [(length: Int, range: Range<Int>)] = []
        var runStart = 0
        for position in byLength.indices
        where position == byLength.count - 1
            || lengths[byLength[position]] != lengths[byLength[position + 1]]
        {
            runs.append((lengths[byLength[position]], runStart..<position + 1))
            runStart = position + 1
        }
        rightByLength = byLength
        lengthRuns = runs
    }

    /// Compares some left names with all right names and returns the pairs that are similar enough.
    ///
    /// Most pairs need no exact distance. The lengths of the names or the counts of their
    /// characters already show that they are too different.
    ///
    /// - Parameter rows: The indexes of the left names.
    func candidates(forLeft rows: Range<Int>) -> [FuzzyCandidate] {
        var found: [FuzzyCandidate] = []
        // The calculation needs one cell more than the longest name has characters
        var row = [Int](repeating: 0, count: limits.count)
        // The places of each character in the current left name, for `bitParallelDistance`
        var masks = [UInt64](repeating: 0, count: characterCount)
        codes.withUnsafeBufferPointer { codes in
            row.withUnsafeMutableBufferPointer { row in
                masks.withUnsafeMutableBufferPointer { masks in
                    for leftIndex in rows {
                        let leftLength = lengths[leftIndex]
                        let leftCounts = counts[leftIndex]
                        let leftName = UnsafeBufferPointer(
                            rebasing: codes[starts[leftIndex]..<starts[leftIndex] + leftLength])
                        // The fast algorithm works only for names of 64 characters or less. It
                        // needs the masks of a left name only once for all right names.
                        let bitParallel = (1...longestBitParallelPattern).contains(leftLength)
                        if bitParallel {
                            for (position, code) in leftName.enumerated() {
                                masks[Int(code)] |= 1 << position
                            }
                        }
                        for run in lengthRuns {
                            let longer = max(leftLength, run.length)
                            let limit = limits[longer]
                            guard limit >= 0, abs(leftLength - run.length) <= limit else {
                                continue
                            }
                            for position in run.range {
                                let rightIndex = rightByLength[position]
                                guard leftCounts.fewestEdits(to: counts[rightIndex]) <= limit
                                else {
                                    continue
                                }
                                let rightName = UnsafeBufferPointer(
                                    rebasing: codes[
                                        starts[rightIndex]..<starts[rightIndex] + run.length])
                                let distance =
                                    bitParallel
                                    ? bitParallelDistance(
                                        patternLength: leftLength,
                                        masks: UnsafeBufferPointer(masks), text: rightName,
                                        limit: limit)
                                    : levenshteinDistance(
                                        leftName, rightName, limit: limit, row: row)
                                guard let distance else {
                                    continue
                                }
                                found.append(
                                    FuzzyCandidate(
                                        left: leftIndex, right: rightIndex,
                                        similarity: similarity(
                                            distance: distance, maxLength: longer),
                                        sameDirectory: directories[leftIndex]
                                            == directories[rightIndex]
                                    ))
                            }
                        }
                        if bitParallel {
                            for code in leftName {
                                masks[Int(code)] = 0
                            }
                        }
                    }
                }
            }
        }
        return found
    }
}
