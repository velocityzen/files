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
    /// The left paths are also in ``common`` or ``modified``, or in ``unreadableFiles``. Two
    /// different names can match in these cases:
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
    /// This set also contains files for which a pattern gives no usable path, and the
    /// ``unreadableFiles``. Use ``skipReason(for:)`` to find the reason for each item.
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

    /// The files that exist on both sides but cannot be compared, by their left paths.
    ///
    /// One of the two files cannot be read, so it is not known whether they are different. These
    /// files are also in ``skipped``. The JSON form of a difference contains only the text of a
    /// reason, so this set is empty for a difference from a JSON file.
    public var unreadableFiles: Set<String> {
        skipped.filter { path in
            if case .unreadableFile = skipReason(for: path) { true } else { false }
        }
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
        // Each skipped item has a reason, also if it is the usual one
        let reasons = skipReasons.merging(
            skipped.map { ($0, skipReason(for: $0)) }, uniquingKeysWith: { known, _ in known })
        try container.encode(reasons.mapValues(\.description), forKey: .skipReasons)
        try container.encode(newPaths, forKey: .newPaths)

        let summary = Summary(
            onlyInLeftCount: onlyInLeft.count,
            onlyInRightCount: onlyInRight.count,
            modifiedCount: modified.count,
            commonCount: common.count,
            identical: !hasDifferences && unreadableFiles.isEmpty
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
    func merging(_ other: DirectoryDifference) -> DirectoryDifference {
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
    func skipping(
        _ items: Set<String>, _ reasons: [String: SkipReason] = [:]
    ) -> DirectoryDifference {
        DirectoryDifference(
            onlyInLeft: onlyInLeft, onlyInRight: onlyInRight, common: common, modified: modified,
            matches: matches, skipped: skipped.union(items),
            skipReasons: skipReasons.merging(reasons) { own, _ in own }, newPaths: newPaths)
    }
}

extension DirectoryDifference {
    /// A Boolean value that indicates whether the left directory has files. Ignored files do not
    /// count.
    var hasLeftFiles: Bool {
        !(onlyInLeft.isEmpty && common.isEmpty && modified.isEmpty && newPaths.isEmpty
            && unreadableFiles.isEmpty)
    }

    /// The right files that match a left file, also if one of the two cannot be read.
    var rightFiles: [String] {
        common.union(modified).union(unreadableFiles).map(rightPath(for:))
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
