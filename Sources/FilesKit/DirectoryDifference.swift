import FP
import Foundation

/// Represents the differences between two directories
public struct DirectoryDifference: Sendable, Codable {
    public let onlyInLeft: Set<String>
    public let onlyInRight: Set<String>
    public let common: Set<String>

    /// Files that exist in both but have different content
    public let modified: Set<String>

    /// Pairs of files with different names: left relative path (as listed in `common` or
    /// `modified`) to the right relative path it was matched with. A pair is a fuzzy match,
    /// two names the volume takes as one, such as `a` and `A` on a case-insensitive volume, or
    /// two names that differ only in Unicode form, such as "\u{E9}" and "e\u{301}". Each side's
    /// path is that side's own spelling. A comparison that skips right-only files finds each
    /// left file on the right by the left's name, as the volume looks it up, and pairs it with
    /// the right's own spelling of that name.
    public let matches: [String: String]

    /// Items on either side that are neither files nor folders, such as symbolic links and
    /// named pipes. They are left out of the comparison on both sides, with everything at or
    /// inside their paths on the other side, also under another spelling that the volume
    /// takes as the same name, so a sync neither copies over them nor deletes what faces them.
    /// A comparison that doesn't scan the whole right lists a right item it meets by the
    /// left's name for it.
    ///
    /// Also files that patterns name but that got no path of their own, for a reason in
    /// `skipReasons`.
    public let skipped: Set<String>

    /// Why an item in `skipped` was left out. One that is not here is neither a file nor a
    /// folder.
    public let skipReasons: [String: SkipReason]

    /// Left files that a pattern gives a path on the right: left relative path to that path.
    /// Such a file is compared with the right file at its new path, and with no other.
    public let newPaths: [String: String]

    /// Returns true if there are any differences between the directories
    public var hasDifferences: Bool {
        !onlyInLeft.isEmpty || !onlyInRight.isEmpty || !modified.isEmpty
    }

    /// Right relative path for a left file: that of its pair in `common` or `modified`, or
    /// where a copy of it goes
    public func rightPath(for leftPath: String) -> String {
        matches[leftPath] ?? newPaths[leftPath] ?? leftPath
    }

    /// Why an item in `skipped` was left out
    public func skipReason(for path: String) -> SkipReason {
        skipReasons[path] ?? .notFileOrFolder
    }

    // Custom coding keys to maintain JSON compatibility
    private enum CodingKeys: String, CodingKey {
        case onlyInLeft, onlyInRight, common, modified, matches, skipped, skipReasons, newPaths
        case summary
    }

    // Helper struct for JSON encoding/decoding summary
    private struct Summary: Codable {
        let onlyInLeftCount: Int
        let onlyInRightCount: Int
        let modifiedCount: Int
        let commonCount: Int
        let identical: Bool
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Decode arrays and convert to sets
        let leftArray = try container.decode([String].self, forKey: .onlyInLeft)
        let rightArray = try container.decode([String].self, forKey: .onlyInRight)
        let commonArray = try container.decode([String].self, forKey: .common)
        let modifiedArray = try container.decode([String].self, forKey: .modified)

        self.onlyInLeft = Set(leftArray)
        self.onlyInRight = Set(rightArray)
        self.common = Set(commonArray)
        self.modified = Set(modifiedArray)

        // Snapshots written before fuzzy pairs were recorded have no matches
        self.matches =
            try container.decodeIfPresent([String: String].self, forKey: .matches) ?? [:]
        self.skipped = Set(try container.decodeIfPresent([String].self, forKey: .skipped) ?? [])

        // Snapshots written before patterns have neither
        self.skipReasons =
            try container.decodeIfPresent([String: String].self, forKey: .skipReasons)?
            .mapValues(SkipReason.recorded) ?? [:]
        self.newPaths =
            try container.decodeIfPresent([String: String].self, forKey: .newPaths) ?? [:]

        // Summary is optional and we don't need to store it
        _ = try? container.decodeIfPresent(Summary.self, forKey: .summary)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        // Encode sets as sorted arrays
        try container.encode(Array(onlyInLeft).sorted(), forKey: .onlyInLeft)
        try container.encode(Array(onlyInRight).sorted(), forKey: .onlyInRight)
        try container.encode(Array(common).sorted(), forKey: .common)
        try container.encode(Array(modified).sorted(), forKey: .modified)
        try container.encode(matches, forKey: .matches)
        try container.encode(Array(skipped).sorted(), forKey: .skipped)
        try container.encode(skipReasons.mapValues(\.description), forKey: .skipReasons)
        try container.encode(newPaths, forKey: .newPaths)

        // Add summary for better readability
        let summary = Summary(
            onlyInLeftCount: onlyInLeft.count,
            onlyInRightCount: onlyInRight.count,
            modifiedCount: modified.count,
            commonCount: common.count,
            identical: !hasDifferences
        )
        try container.encode(summary, forKey: .summary)
    }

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

    /// Both differences in one. No file is in both.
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

    /// The same difference, with these items skipped
    fileprivate func skipping(
        _ items: Set<String>, _ reasons: [String: SkipReason] = [:]
    ) -> DirectoryDifference {
        DirectoryDifference(
            onlyInLeft: onlyInLeft, onlyInRight: onlyInRight, common: common, modified: modified,
            matches: matches, skipped: skipped.union(items),
            skipReasons: skipReasons.merging(reasons) { own, _ in own }, newPaths: newPaths)
    }
}

public enum DirectoryDifferenceError: Error, Sendable, LocalizedError {
    case invalidDirectory(String)
    case accessDenied(String)

    public var errorDescription: String? {
        switch self {
            case .invalidDirectory(let path): "Invalid directory: \(path)"
            case .accessDenied(let message): "Access denied: \(message)"
        }
    }
}

/// Specifies what files from the right directory to include in the comparison result
public enum IncludeOnlyInRight: Sendable {
    /// Include all files from the right directory (full comparison)
    case all
    /// Don't include any files only in right (most optimized). Each left file is found on
    /// the right by its name, as the volume looks it up: a volume that keeps names in another
    /// case apart finds no file in the other case. A right file in the other Unicode form is
    /// found on any volume, when its whole path is in that one form.
    case none
    /// Include only files in right's leaf directories that match left's leaf directories
    case leafFoldersOnly
}

/// Compares two directories and returns their differences. A left file and a right file
/// whose names differ but that the volume takes as one name, such as `a` and `A` on a
/// case-insensitive volume, are one file in every mode: a copy of either would replace the
/// other. So are two names that differ only in Unicode form, which compare equal as Swift
/// strings: each side's file is read by its own spelling, so a volume that keeps the forms
/// apart finds both.
/// - Parameters:
///   - leftPath: Path to the left directory
///   - rightPath: Path to the right directory
///   - recursive: Whether to compare subdirectories recursively (default: true)
///   - includeOnlyInRight: Specifies what files from the right directory to include (default: .all)
///   - ignore: Optional ignore patterns to skip certain files (default: nil, will auto-load from .filesignore files)
///   - matchPrecision: Similarity threshold for fuzzy file matching (0.0 to 1.0, default: 1.0).
///                     1.0 means exact matches only. Lower values enable fuzzy matching based on Levenshtein distance.
///   - sizeTolerance: Maximum allowed file size difference ratio for fuzzy-matched files (0.0 to 1.0, default: 0.0).
///                    Only applies to fuzzy-matched pairs. 0.0 means exact content comparison.
///                    Higher values allow more size difference (e.g., 0.2 allows 20% size difference).
///   - concurrentReads: How many pairs of files are read and compared at once; below 1 counts
///                      as 1 (default: `defaultConcurrentReads`). Raise it for volumes where
///                      each read waits on the network.
///   - patterns: Where the left's images, music and videos are on the right, by their tags
///               (default: none, so every file is at its own path). A file that a pattern
///               names is compared by its exact new path, never by a fuzzy match.
///   - onTagsRead: Told how far the reading of tags is, which comes before the comparison
/// - Returns: A `Result` containing either the `DirectoryDifference` or a `DirectoryDifferenceError`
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
    // A concurrent traverse needs at least one transform in flight
    let concurrentReads = max(1, concurrentReads)

    if case .failure(let error) = validateDirectories(leftPath: leftPath, rightPath: rightPath) {
        return .failure(error)
    }

    // Load ignore patterns
    let patterns =
        if let ignore { ignore } else {
            await Ignore.load(leftPath: leftPath, rightPath: rightPath)
        }
    if let error = patterns.errors.first {
        return .failure(.accessDenied(error.localizedDescription))
    }

    // Scan left directory and choose comparison strategy
    do {
        let scanned = try await scanDirectory(
            at: leftPath,
            recursive: recursive,
            ignore: patterns
        )

        // Files that a pattern names are found on the right by their new paths, and then only
        // the others are left to compare by their own
        let newPaths = await pathPatterns.newPaths(
            of: scanned.files, in: absolutePath(leftPath),
            ignoring: { isIgnored($0, by: patterns) }, concurrentReads: concurrentReads,
            onTagsRead: onTagsRead)
        let named = try await namedComparison(
            leftPath: leftPath, rightPath: rightPath, newPaths: newPaths, leftSizes: scanned.sizes,
            ignore: patterns, concurrentReads: concurrentReads)
        let left = scanned.without(named)

        // Choose the appropriate comparison strategy based on includeOnlyInRight mode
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

/// Compares the files that patterns name with the right files at their new paths. Each path is
/// looked up on the right, so this costs the same in every mode.
///
/// Two left files can get one path. If the right has a file there, each is compared with it.
/// If not, the first by its own path gets it, and the others are skipped: they would replace
/// the first, or are the same as it.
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
    // The left files that get one name on the right's volume, the first one first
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

    // What the files after the first of each group are compared with: the right file that has
    // the path, or else the first, which gets it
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
            // Also a file that has the right's name already, if its new path is another
            // spelling of it: without the pair, the right file looks like one of its own
            for path in group where path != rightName || newPaths.paths[path] != rightName {
                matches[path] = rightName
            }
            let same = found.common.contains(newPath) ? group : Array(group.dropFirst())
            common.formUnion(same.filter { !different.contains($0) })
            modified.formUnion(group.filter { !common.contains($0) })
        } else if Set([newPath]).excluding(found.skipped).isEmpty {
            // A link or another such item is in the way, on the right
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

/// Validates that both paths are valid directories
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

/// Full comparison mode: scans both directories completely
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

/// Compares directories using exact filename matching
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

/// Compares directories using fuzzy filename matching for unmatched files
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

/// Pairs left and right files whose names differ but that the volume takes as one name,
/// such as `a` and `A` on a case-insensitive volume: the left's name finds the right file
/// on the right, or the right's name finds the left file on the left. The file system
/// decides, so its own rules for case and Unicode forms apply. A file that two names
/// reach, such as a hard link, pairs with neither.
/// - Returns: Left relative path to right relative path, each file in one pair at most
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
    // Most names find nothing on the other side, so each side's identities are read only
    // once a name finds something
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

/// Pairs the names both sides have that are one name as Swift strings compare, but spelled
/// in another Unicode form, such as "\u{E9}" and "e\u{301}": a volume that keeps the forms
/// apart finds each file only by its own spelling.
/// - Returns: Left relative path to right relative path
private func otherForms(of left: Set<String>, in right: Set<String>) -> [String: String] {
    // Only a name with a scalar beyond ASCII has another form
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

/// Compares the content of fuzzy-matched pairs, up to `concurrentReads` pairs at once
/// - Returns: Left paths of pairs treated as the same file, and of pairs that differ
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
    // The tasks get indices and give back only whether each pair differs, so no path is
    // retained on the way in or out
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

/// Optimized comparison mode: only checks if left files exist in right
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
    // If matchPrecision is 1.0, use exact matching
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

    // For fuzzy matching in optimized mode, we need to scan the right directory
    // because we don't know which files might be similar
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

/// Leaf folders comparison mode: scans left's leaf directories on the right side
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
    // Derive leaf directories from the files we already scanned
    let leftLeafDirs = findLeafDirectoriesFromFiles(left.files.union(named.newPaths.values))
    let rightLeaves = try await scanLeafDirectories(
        at: rightPath,
        leafDirs: leftLeafDirs,
        ignore: ignore
    )
    // The lookup of each left file on the right finds the items the left's files face
    let filesLeft = left.files.excluding(rightLeaves.skipped)
    let filesInRightLeaves = rightLeaves.files.subtracting(named.rightFiles)
        .clear(of: left.skipped, on: leftPath)

    // Every left file is looked for on the right first, since the leaf folders scanned hold
    // only some of them
    let (found, foundModified, skipped, lookedUp) = try await checkLeftFilesInRight(
        leftFiles: filesLeft,
        leftPath: leftPath,
        rightPath: rightPath,
        ignore: ignore,
        leftSizes: left.sizes,
        concurrentReads: concurrentReads
    )
    let sizes = FileSizes(left: left.sizes, right: rightLeaves.sizes)
    // A volume that keeps the Unicode forms apart finds no file by the other form: one in a
    // leaf folder is read by each side's spelling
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

    // With exact names, the files the left doesn't have in its leaf folders are right-only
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

    // With fuzzy matching, the files with no namesake are paired with the right files in the
    // leaf folders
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

/// Checks which files from left exist in right and which are modified, and which face an
/// item on the right that is neither a file nor a folder, such as a symbolic link
/// This is an optimization that avoids scanning the entire right directory
/// - Parameter leftNames: The left's own path for each of `leftFiles` that has another one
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
    // The full scan doesn't look inside a symbolic link to a folder, so neither does this
    let blocked = otherItems(among: Set(leftFiles.flatMap(folders(of:))), in: rightBase)
    let lookUps = Array(leftFiles.excluding(blocked))
    let listed = await listedRightItems(
        of: lookUps, in: rightBase, canonicalBase: canonicalRight, ignoresCase: ignoresCase,
        concurrentReads: concurrentReads)
    let statuses = try await Array(zip(lookUps, listed)).traverseAsync(
        concurrency: concurrentReads
    ) {
        relativePath, listedItem -> Result<(String, FileStatus, String?), FileSystemError> in
        // A path its right folder listed is found by the left's spelling, and has it
        let (spelling, kind) =
            listedItem.map { (relativePath, $0.kind) } ?? lookUp(relativePath, in: rightBase)
        switch kind {
            case .file:
                break
            case .other:
                return .success((relativePath, .skipped, nil))
            case .folder, nil:
                // A folder where the left has a file is not that file
                return .success((relativePath, .onlyInLeft, nil))
        }
        // The volume can find the file under the right's own spelling, in another case or
        // Unicode form. That is a pair, unless a pattern ignores that spelling: the full scan
        // finds no such file then.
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
                break  // Will be in onlyInLeft by subtraction
        }
        pairs[file] = rightName
    }
    return (common, modified, skipped, pairs)
}

/// The fewest of the left's files a right folder must hold to be listed: one file is looked up
/// for less than a listing costs
private let fewestFilesToList = 2

/// The kinds of the right's items for the left paths that a listing of their right folder
/// settles, in the order of the paths, each folder listed once: a path whose folder the
/// volume spells as the left does, and whose name the folder holds byte for byte. Such a path
/// needs no look-up of its own, and the right's own spelling of it is the left's. A folder is
/// read only so far, so a large one costs no more than looking its paths up. Every path a
/// listing doesn't settle, nil here, is looked up on its own.
///
/// The paths are compared by their bytes where they are, through hashes, so the cost is a few
/// arrays in all and one for each folder, never one for each path or item, and the paths are
/// touched only where a hash matches.
@concurrent
private func listedRightItems(
    of paths: [String], in base: String, canonicalBase: String?, ignoresCase: Bool,
    concurrentReads: Int
) async -> [ListedItem?] {
    guard !paths.isEmpty else {
        return []
    }
    // By folder hash, then by name hash: each folder's paths are one run. Two folders that
    // only share a hash share a run, and a name is found only in its own folder's listing.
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
        // In a folder the volume spells another way, every file has another spelling too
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
        // Through a buffer, as each read of the captured array would retain it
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

/// A right item a folder listing found, and its size if it is a file and the listing gives
/// sizes
private struct ListedItem: Sendable {
    let kind: ItemKind
    let size: Int64?
}

/// A left path by its index, with hashes of the bytes of its folder and of its name. It holds
/// no string, so sorting and searching these retains nothing.
private struct ListedKey: Sendable {
    let folderHash: UInt64
    let nameHash: UInt64
    let index: Int
}

/// The bytes of a path's folder and name, split at its last "/" byte, as the volume splits
/// it. Strings that differ only in Unicode form are equal, so paths are compared as bytes.
private func folderAndName(of path: String) -> (
    folder: Substring.UTF8View, name: Substring.UTF8View
) {
    let utf8 = path.utf8
    guard let slash = utf8.lastIndex(of: UInt8(ascii: "/")) else {
        return (utf8.prefix(0), utf8[...])
    }
    return (utf8[..<slash], utf8[utf8.index(after: slash)...])
}

/// The FNV-1a hash of some bytes
func byteHash(_ bytes: some Sequence<UInt8>) -> UInt64 {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in bytes {
        hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
    }
    return hash
}

/// The right's item for a left path, and the spelling that found it: the left's, or, for a
/// path beyond ASCII the volume doesn't find, the same path in the composed or decomposed
/// Unicode form. A volume that keeps the forms apart, as on Linux, holds the right's file
/// only under its own. The other forms are tried only through real folders, never a link.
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

/// The name the right's item found by `spelling` has. Only macOS tells, and only a volume that
/// ignores case, or a name beyond ASCII, which its volumes find in either Unicode form, can
/// give the item another one.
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

private func isASCII(_ path: String) -> Bool {
    path.utf8.allSatisfy { $0 < 0x80 }
}

/// Whether the volume of a folder finds a name in another case, as macOS volumes usually do.
/// Elsewhere this can't tell, and a name's own spelling is the one looked up.
private func volumeIgnoresCase(at path: String) -> Bool {
    #if canImport(Darwin)
    return pathconf(path, _PC_CASE_SENSITIVE) != 1
    #else
    return false
    #endif
}

/// The path of an item relative to a folder, by the names the volume has for it, or nil when
/// the volume can't tell
private func ownName(of path: String, in canonicalBase: String?) -> String? {
    guard let canonicalBase, let canonical = canonicalPath(path),
        canonical.hasPrefix(canonicalBase + "/")
    else {
        return nil
    }
    return String(canonical.dropFirst(canonicalBase.count + 1))
}

/// Whether a scan skips the file at this relative path: the file, or a folder it is in, is
/// ignored
private func isIgnored(_ relativePath: String, by ignore: Ignore) -> Bool {
    folders(of: relativePath).contains { ignore.shouldIgnore($0, isDirectory: true) }
        || ignore.shouldIgnore(relativePath, isDirectory: false)
}

private enum FileStatus {
    case same
    case modified
    case onlyInLeft
    case skipped
}

/// The folders a relative path is in, outermost first
func folders(of path: String) -> [String] {
    var folders: [String] = []
    var index = path.startIndex
    while let slash = path[index...].firstIndex(of: "/") {
        folders.append(String(path[..<slash]))
        index = path.index(after: slash)
    }
    return folders
}

/// The paths among these whose items are neither files nor folders, such as symbolic links
private func otherItems(among paths: Set<String>, in base: String) -> Set<String> {
    paths.filter { itemKind(at: joinPath(base, $0)) == .other }
}

/// What a scan found: the files, and the items that are neither files nor folders, such as
/// symbolic links and named pipes, which are left out of the comparison
struct Scan {
    var files = Set<String>()
    var skipped = Set<String>()
    /// Why a folder in `skipped` can't be listed. Such a folder is not an empty one: a mirror
    /// that took it as empty would delete what the other side has there.
    var closed: [String: String] = [:]
    /// The files' sizes as the scan read them, so comparing a pair needs no lstat
    var sizes: [String: Int64] = [:]

    /// The reasons for the right side, where a closed folder hides no file that has a new path
    var closedReasons: [String: SkipReason] {
        closed.mapValues { .closedFolder($0, hasPatterns: false) }
    }

    /// The scan without the files that a comparison by pattern settled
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
    /// The right files that are paired with a left one
    var rightFiles: [String] {
        common.union(modified).map(rightPath(for:))
    }
}

/// Sizes of the left's and the right's files that a scan read, each by its side's own
/// relative path
private struct FileSizes: Sendable {
    var left: [String: Int64] = [:]
    var right: [String: Int64] = [:]
}

extension Set<String> {
    /// The paths that meet none of the other side's skipped items: not at one's path nor
    /// inside it, by the same name or by another spelling that the volume on the other side
    /// takes as that name
    fileprivate func clear(of skipped: Set<String>, on otherSide: String) -> Set<String> {
        let paths = excluding(skipped)
        guard !skipped.isEmpty else {
            return paths
        }
        // Only the volume can tell which other spellings name an item, but only a path at or
        // inside one that folds to an item's path in case and Unicode form can, so only those
        // are looked up: one item doesn't cost a look-up for every file
        let folded = Set(skipped.map(Self.folded))
        let candidates = paths.filter { path in
            (folders(of: path) + [path]).contains { folded.contains(Self.folded($0)) }
        }
        guard !candidates.isEmpty else {
            return paths
        }
        let base = absolutePath(otherSide)
        let among = Set(candidates.flatMap { folders(of: $0) + [$0] })
        // A folder that can't be listed is one of them too, by whatever name it is found
        let items = Set<ItemIdentity>(skipped.compactMap { itemIdentity(at: joinPath(base, $0)) })
        let named = among.filter { path in
            itemIdentity(at: joinPath(base, path)).map(items.contains) ?? false
        }
        return paths.excluding(otherItems(among: among, in: base).union(named))
    }

    /// A path with its letters case-folded. Strings that differ only in Unicode form are
    /// already equal.
    private static func folded(_ path: String) -> String {
        path.folding(options: .caseInsensitive, locale: nil)
    }

    /// The paths that are not one of `skipped`, nor inside one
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

/// Derives leaf directories from a set of file paths
/// A leaf directory is one that contains files but has no subdirectories
private func findLeafDirectoriesFromFiles(_ files: Set<String>) -> Set<String> {
    var allDirectories = Set<String>()
    var directoriesWithSubdirs = Set<String>()

    // Extract all directories from file paths
    for filePath in files {
        let components = (filePath as NSString).pathComponents

        // Build directory path incrementally
        for i in 0..<(components.count - 1) {  // Exclude the file name
            let dirPath = components[0...i].joined(separator: "/")
            if !dirPath.isEmpty && dirPath != "." {
                allDirectories.insert(dirPath)

                // Mark parent directories as having subdirectories
                if i > 0 {
                    let parentPath = components[0..<i].joined(separator: "/")
                    if !parentPath.isEmpty && parentPath != "." {
                        directoriesWithSubdirs.insert(parentPath)
                    }
                }
            }
        }
    }

    // Leaf directories are those without subdirectories
    return allDirectories.subtracting(directoriesWithSubdirs)
}

/// Scans only files within specified leaf directories
@concurrent
private func scanLeafDirectories(
    at path: String,
    leafDirs: Set<String>,
    ignore: Ignore
) async throws -> Scan {
    try await Task.detached {
        let baseURL = URL(fileURLWithPath: path)
        let root = ScanRoot(baseURL)

        // A leaf folder on the right that is, or is in, a symbolic link is not scanned: the
        // full scan doesn't look inside one
        var scan = Scan()
        scan.skipped = otherItems(
            among: Set(leafDirs.flatMap { folders(of: $0) + [$0] }),
            in: baseURL.path(percentEncoded: false))

        // Scan each leaf directory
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

                // The path by the right's own names, so a pattern that ignores one of its
                // folders hides it, as in the full scan, also when the left spells it
                // another way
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

/// What a scan reads of each item, read ahead with the listing. One set serves every item: a
/// set built for each would cost an allocation and its keys' retains every time.
private let scannedKeys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]

/// Scans a directory and returns relative paths of all files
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
                // Like .gitignore, an ignored directory hides everything inside it,
                // so there is no need to walk it
                if ignore.shouldIgnore(relativePath, isDirectory: true) {
                    enumerator.skipDescendants()
                }
            } else if ignore.shouldIgnore(relativePath, isDirectory: false) {
                continue
            } else if resourceValues.isRegularFile == true {
                scan.files.insert(relativePath)
                scan.sizes[relativePath] = resourceValues.fileSize.map(Int64.init)
            } else {
                // A symbolic link or named pipe: reading one can fail or never end
                scan.skipped.insert(relativePath)
            }
        }

        for (url, problem) in failures {
            // A volume can go away while it is read
            guard !root.isRoot(url) else {
                throw DirectoryDifferenceError.accessDenied(
                    "\(path) cannot be listed: \(problem)")
            }
            scan.closed[root.relativePath(of: url)] = problem
        }
        if !scan.closed.isEmpty {
            // Part of a folder can be listed before the listing fails
            scan.skipped.formUnion(scan.closed.keys)
            scan.files = scan.files.excluding(Set(scan.closed.keys))
        }
        return scan
    }.value
}

/// Standardized path of a URL without a trailing slash
private func standardizedPath(of url: URL) -> String {
    var path = url.standardizedFileURL.path(percentEncoded: false)
    if path.hasSuffix("/") {
        path = String(path.dropLast())
    }
    return path
}

/// The directory a scan starts from, for finding the relative paths of what it enumerates
private struct ScanRoot {
    /// How enumerated paths may start, each ending in a slash: the directory's canonical
    /// path, which the enumerator on macOS builds its URLs from, then the path it was given
    let prefixes: [String]
    let standardizedPath: String

    init(_ url: URL) {
        let path = url.path(percentEncoded: false)
        self.prefixes = [canonicalPath(path), path].compactMap(\.self)
            .map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        self.standardizedPath = FilesKit.standardizedPath(of: url)
    }

    func isRoot(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        return prefixes.contains(path.hasSuffix("/") ? path : path + "/")
            || FilesKit.standardizedPath(of: url) == standardizedPath
    }

    /// Path of an enumerated URL relative to the root. The root is cut off as text;
    /// standardizing each URL checks the disk twice, and is only the fallback for a URL that
    /// starts with neither prefix.
    func relativePath(of url: URL) -> String {
        let path = url.path(percentEncoded: false)
        // A loop, as a closure over `path` would retain it for each item
        for prefix in prefixes where path.hasPrefix(prefix) {
            // Directory URLs end in a slash, which standardizing drops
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

/// Finds files that exist in both directories but have different content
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

/// How many pairs of files are compared at once unless a caller says otherwise. Opening files
/// is where comparing small files spends its time, and on an SSD opens contend in the kernel:
/// past a few at once, more threads only burn CPU. On a network volume each open waits on the
/// server instead, so more at once can be faster there.
public let defaultConcurrentReads = 4

/// Compares two files to determine if they have different content. It reads in place, so it
/// is called from `@concurrent` code, which runs off any actor.
private func filesAreDifferent(
    _ path1: String, _ path2: String, sizes: (Int64?, Int64?) = (nil, nil)
) -> Result<Bool, FileSystemError> {
    // First compare file sizes for quick check, then content
    flatten(fileSize(at: path1, known: sizes.0), fileSize(at: path2, known: sizes.1))
        .flatMap { left, right in
            left != right
                ? .success(true) : fileContentsEqual(path1, path2).map { equal in !equal }
        }
}

/// A file's size: the one a scan or listing read, or else the one lstat reads now
private func fileSize(at path: String, known: Int64?) -> Result<Int64, FileSystemError> {
    known.map { .success($0) } ?? fileAttributes(at: path).map(\.size)
}

/// Compares two files to determine if they have similar sizes within a tolerance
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

            // One rounding, of the exact ratio: a pair exactly as far apart as a tolerance the
            // user typed, such as 100 and 157 bytes at 0.57, gets that tolerance's value.
            // `100 * 0.57` is 56.99999999999999, which falls just below it.
            return Double(max(left, right) - min(left, right)) / Double(min(left, right))
                <= tolerance
        }
}

// MARK: - JSON Comparison

/// Compares two JSON comparison result files and returns their differences
/// - Parameters:
///   - leftPath: Path to the left JSON file
///   - rightPath: Path to the right JSON file
/// - Returns: A `DirectoryDifference` representing the differences between the two comparison results
/// - Throws: `DirectoryDifferenceError` if files are invalid or inaccessible
public func compareSnapshots(
    left leftPath: String,
    right rightPath: String
) async throws -> DirectoryDifference {
    // Load both JSON files concurrently
    async let leftDiff = try loadJSONFile(at: leftPath)
    async let rightDiff = try loadJSONFile(at: rightPath)

    // Wait for both to complete and compare
    return try await compareDirectoryDifferences(left: leftDiff, right: rightDiff)
}

/// Loads and decodes a JSON file into a DirectoryDifference
/// - Parameter path: Path to the JSON file
/// - Returns: A decoded `DirectoryDifference`
/// - Throws: `DirectoryDifferenceError` if file is invalid or inaccessible
@concurrent
private func loadJSONFile(at path: String) async throws -> DirectoryDifference {
    try await Task.detached {
        // Validate that file exists
        guard fileExists(at: path) else {
            throw DirectoryDifferenceError.invalidDirectory(path)
        }

        // Read file
        let data = try fileContents(at: path)
            .mapError { DirectoryDifferenceError.accessDenied($0.localizedDescription) }
            .get()

        // Decode JSON
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(DirectoryDifference.self, from: data)
        } catch {
            throw DirectoryDifferenceError.accessDenied(
                "Could not decode JSON from \(path): \(error)")
        }
    }.value
}

/// Compares two DirectoryDifference structures to find meta-differences
/// This shows what files changed status between two comparison snapshots
private func compareDirectoryDifferences(
    left: DirectoryDifference,
    right: DirectoryDifference
) -> DirectoryDifference {
    // Collect all files from both comparisons
    let leftAllFiles = left.onlyInLeft
        .union(left.onlyInRight)
        .union(left.common)
        .union(left.modified)

    let rightAllFiles = right.onlyInLeft
        .union(right.onlyInRight)
        .union(right.common)
        .union(right.modified)

    // Files that exist in left comparison but not in right
    let onlyInLeft = leftAllFiles.subtracting(rightAllFiles)

    // Files that exist in right comparison but not in left
    let onlyInRight = rightAllFiles.subtracting(leftAllFiles)

    // Files in both comparisons
    let commonFiles = leftAllFiles.intersection(rightAllFiles)

    // Find files that changed status between comparisons
    var modified = Set<String>()
    var unchanged = Set<String>()

    for file in commonFiles {
        let leftStatus = getFileStatus(in: left, file: file)
        let rightStatus = getFileStatus(in: right, file: file)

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

/// Helper to determine the status of a file in a DirectoryDifference
private func getFileStatus(in diff: DirectoryDifference, file: String) -> String {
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

/// Finds fuzzy matches between two sets of files based on name similarity
/// - Parameters:
///   - leftFiles: Files from the left directory
///   - rightFiles: Files from the right directory
///   - threshold: Minimum similarity threshold (0.0 to 1.0)
///   - pairsPerTask: About how many pairs of names one task compares. Every left name is
///     compared with every right name, so many names are split across tasks that run at
///     once, and few are compared in one.
/// - Returns: A dictionary mapping left files to their best matching right files
///
/// Every pair above the threshold is scored first, then pairs are assigned best-first,
/// so the result never depends on Set iteration order or on how the work was split. Ties
/// prefer files in the same directory, then the alphabetically first paths.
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

    // Indices follow sorted paths, so comparing them orders pairs by path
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

/// A pair of names at least as alike as the threshold, by their indices in `FuzzyNames`
private struct FuzzyCandidate: Sendable {
    let left: Int
    let right: Int
    let similarity: Double
    let sameDirectory: Bool
}

/// The paths fuzzy matching pairs up, the sorted left ones and then the sorted right ones,
/// with the file name of each as a run of `codes`: its characters as numbers, one for each
/// distinct `Character`, as numbers compare faster. Every left name is compared with every
/// right name, so the comparison reads them where they are and copies none.
private struct FuzzyNames: Sendable {
    let paths: [String]
    let directories: [Substring]
    let starts: [Int]
    let lengths: [Int]
    let codes: [Int32]
    /// How many distinct characters the names hold: their numbers are 0 up to this
    let characterCount: Int
    /// Each name's characters counted, which rules out most pairs before their distance
    let counts: [CharacterCounts]
    let leftCount: Int
    var rightCount: Int { paths.count - leftCount }
    /// The edit limit for each length of the longer name in a pair
    let limits: [Int]
    /// The right names' indices, shortest name first, and the run of them each length has
    let rightByLength: [Int]
    let lengthRuns: [(length: Int, range: Range<Int>)]

    /// Splits each path at its last "/" scalar, as the file system does: a name that starts
    /// with a combining mark joins that slash into one `Character`. Characters that are equal
    /// get the same number.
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

    /// The pairs of these left names with every right name that are alike enough. A run of
    /// right names whose length alone puts them past the limit is skipped without comparing,
    /// and so is a name with more characters the other lacks than the limit allows.
    func candidates(forLeft rows: Range<Int>) -> [FuzzyCandidate] {
        var found: [FuzzyCandidate] = []
        // One cell more than the longest name has characters
        var row = [Int](repeating: 0, count: limits.count)
        // The masks of one left name at a time, for the bit-parallel distance
        var masks = [UInt64](repeating: 0, count: characterCount)
        codes.withUnsafeBufferPointer { codes in
            row.withUnsafeMutableBufferPointer { row in
                masks.withUnsafeMutableBufferPointer { masks in
                    for leftIndex in rows {
                        let leftLength = lengths[leftIndex]
                        let leftCounts = counts[leftIndex]
                        let leftName = UnsafeBufferPointer(
                            rebasing: codes[starts[leftIndex]..<starts[leftIndex] + leftLength])
                        // A name that fits in a word is the pattern for every right name, so
                        // its masks are set once. A longer one takes the banded distance.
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
