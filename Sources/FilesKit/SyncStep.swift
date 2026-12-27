import Foundation

/// One step of a sync. The steps run one after another.
enum SyncStep: Sendable {
    /// One operation on one file.
    case operation(FileOperation)
    /// An operation that is not possible, for example because the file cannot be read.
    case failure(OperationError)
    /// The change of the letter case of folders, before their files change. This has no result.
    case folderNames([FolderName], oldFiles: Set<String>, directory: String)
    /// A left file that replaces a right file with a different name.
    case replacement(Replacement)
    /// Replacements in which the old files are in the way of the new files.
    case blockedReplacements([Replacement], directory: String)

    /// The operations that the step does, in the order in which the sync reports them.
    var operations: [FileOperation] {
        switch self {
            case .operation(let operation): [operation]
            case .folderNames, .failure: []
            case .replacement(let replacement): replacement.operations
            case .blockedReplacements(let replacements, _): replacements.flatMap(\.operations)
        }
    }

    /// The result of the step if it is not possible.
    var failure: OperationError? {
        if case .failure(let error) = self { error } else { nil }
    }

    /// The absolute paths of the folders that get a new file.
    var changedFolders: Set<String> {
        Set(
            operations.filter { $0.type == .copy || $0.type == .update }
                .map { ($0.right as NSString).deletingLastPathComponent })
    }
}

/// A pair of files whose names differ, in a sync with deletions.
///
/// The right directory gets the left file with its name, and loses the right file. The old file
/// stays until the new one is complete.
struct Replacement: Sendable {
    /// The copy of the left file.
    let copy: FileOperation
    /// The deletion of the right file.
    let deletion: FileOperation

    var operations: [FileOperation] { [copy, deletion] }
}

/// A right folder that gets the letter case of the left folder.
struct FolderName: Sendable, Equatable {
    /// The relative path of the right folder.
    let old: String
    /// The relative path of the folder for the copies.
    let new: String
}

/// Makes the steps that replace right files with left files of a different name.
///
/// - Parameters:
///   - replacements: The pairs, in the order in which the sync reports them.
///   - copies: The relative paths of all new files on the right side.
///   - directory: The right directory.
func planReplacements(
    _ replacements: [Replacement], copies: [String], in directory: String
) -> [SyncStep] {
    let oldFiles = Set(replacements.map(\.deletion.relativePath))
    let names = folderNames(for: copies.sorted(), replacing: oldFiles)
    let steps = groupedByConflict(replacements).map { group in
        group.isBlocked
            ? SyncStep.blockedReplacements(group.replacements, directory: directory)
            : .replacement(group.replacements[0])
    }
    return
        (names.isEmpty
        ? [] : [.folderNames(names, oldFiles: oldFiles, directory: directory)]) + steps
}

/// Finds the right folders whose names differ from the names of the left folders only in letter
/// case.
///
/// The first copy into a folder decides its name. If a folder also has other files, it must keep
/// its name, but only the volume knows this.
///
/// - Returns: The folders. A folder comes before its subfolders.
private func folderNames(for copies: [String], replacing oldFiles: Set<String>) -> [FolderName] {
    var oldNames: [String: String] = [:]
    for folder in Set(oldFiles.flatMap(folders)) {
        oldNames[caseFolded(folder)] = folder
    }
    return copies.flatMap(folders).compactMap { new in
        guard let old = oldNames.removeValue(forKey: caseFolded(new)),
            (old as NSString).lastPathComponent != (new as NSString).lastPathComponent
        else {
            return nil
        }
        return FolderName(old: old, new: new)
    }
}

/// Puts replacements into groups, so that no old file is in the way of a new file from a different
/// group.
///
/// Similar names can be in different folders. For example, the file `a/b` replaces `x`, and the
/// file `x/y` replaces `a`. Neither of the two new files has a place before both old files are
/// gone.
///
/// - Returns: The groups in the order of their first members. A group is blocked if an old file is
///   in the way of a new one. Two names that differ only in letter case do not block each other.
private func groupedByConflict(_ replacements: [Replacement])
    -> [(replacements: [Replacement], isBlocked: Bool)]
{
    var atPath: [String: [Int]] = [:]
    var inFolder: [String: [Int]] = [:]
    for (index, replacement) in replacements.enumerated() {
        let path = caseFolded(replacement.deletion.relativePath)
        atPath[path, default: []].append(index)
        for folder in folders(of: path) {
            inFolder[folder, default: []].append(index)
        }
    }

    var neighbors: [Int: Set<Int>] = [:]
    for (index, replacement) in replacements.enumerated() {
        let path = caseFolded(replacement.copy.relativePath)
        let sameName = (atPath[path] ?? []).filter { $0 != index }
        let blocking =
            sameName + (inFolder[path] ?? []) + folders(of: path).flatMap { atPath[$0] ?? [] }
        for other in blocking {
            neighbors[index, default: []].insert(other)
            neighbors[other, default: []].insert(index)
        }
    }

    var seen: Set<Int> = []
    return replacements.indices.compactMap { first in
        guard seen.insert(first).inserted else {
            return nil
        }
        var group = [first]
        var next = 0
        while next < group.count {
            group += (neighbors[group[next]] ?? []).filter { seen.insert($0).inserted }
            next += 1
        }
        return (group.sorted().map { replacements[$0] }, neighbors[first] != nil)
    }
}
