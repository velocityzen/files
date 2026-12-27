import FP

/// The result of the comparison of one left file with the right side.
enum FileStatus: Sendable {
    /// Both files have the same content.
    case same
    /// The two files have different content.
    case modified
    /// The right side has no file at the path.
    case onlyInLeft
    /// The right side has an item that is not a file or a folder, such as a symbolic link.
    case blocked
    /// One of the two files cannot be read, so it is not known whether they are different.
    indirect case unreadable(FileSystemError)

    /// Creates a status from a comparison that returns `true` for different files.
    init(isDifferent: Result<Bool, FileSystemError>) {
        self = isDifferent.match({ $0 ? .modified : .same }, FileStatus.unreadable)
    }
}

/// Left files in groups, by the result of their comparison.
struct ComparedFiles: Sendable {
    /// The files that are the same on both sides.
    private(set) var common = Set<String>()
    /// The files with different content.
    private(set) var modified = Set<String>()
    /// The paths at which the right side has an item that is not a file or a folder.
    private(set) var blocked = Set<String>()
    /// The files that cannot be compared because one of the two files cannot be read, with the
    /// reason for each.
    private(set) var unreadable: [String: SkipReason] = [:]
    /// The right path for each file that is spelled differently there.
    private(set) var pairs: [String: String] = [:]

    /// The files that exist on both sides.
    var matched: Set<String> {
        common.union(modified).union(unreadable.keys)
    }

    /// Creates the groups from the status of each file.
    ///
    /// - Parameters:
    ///   - files: Each file with its status, and its right path if this is spelled differently.
    ///   - blocked: More paths at which the right side has an item that is not a file or a folder.
    init(
        _ files: some Sequence<(path: String, status: FileStatus, rightName: String?)>,
        blocked: Set<String> = []
    ) {
        self.blocked = blocked
        for (path, status, rightName) in files {
            switch status {
                case .same: common.insert(path)
                case .modified: modified.insert(path)
                case .blocked: self.blocked.insert(path)
                case .unreadable(let error): unreadable[path] = .unreadableFile(error)
                // The caller finds these files, because they are in no group
                case .onlyInLeft: break
            }
            pairs[path] = rightName
        }
    }

    /// Returns the groups of both comparisons. No file can be in both.
    func merging(_ other: ComparedFiles) -> ComparedFiles {
        var merged = self
        merged.common.formUnion(other.common)
        merged.modified.formUnion(other.modified)
        merged.blocked.formUnion(other.blocked)
        merged.unreadable.merge(other.unreadable) { own, _ in own }
        merged.pairs.merge(other.pairs) { own, _ in own }
        return merged
    }
}

extension DirectoryDifference {
    /// Creates a difference from the groups of a comparison.
    ///
    /// - Parameters:
    ///   - compared: The files that have a match on the right side.
    ///   - onlyInLeft: The files that exist only in the left directory.
    ///   - onlyInRight: The files that exist only in the right directory.
    ///   - matches: The right path for each left file whose match has a different name.
    ///   - skipped: More items that are not part of the comparison.
    ///   - skipReasons: The reasons for these items.
    init(
        _ compared: ComparedFiles, onlyInLeft: Set<String>, onlyInRight: Set<String> = [],
        matches: [String: String], skipped: Set<String> = [],
        skipReasons: [String: SkipReason] = [:]
    ) {
        self.init(
            onlyInLeft: onlyInLeft, onlyInRight: onlyInRight, common: compared.common,
            modified: compared.modified, matches: matches,
            skipped: skipped.union(compared.blocked).union(compared.unreadable.keys),
            skipReasons: skipReasons.merging(compared.unreadable) { _, file in file })
    }
}
