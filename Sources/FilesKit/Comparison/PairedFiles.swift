import FP
import Foundation

/// Finds files with different names that a volume treats as the same name, such as `a` and `A`.
///
/// This looks for each left name on the right side, and for each right name on the left side. The
/// file system does the search, so its own rules for letter case and Unicode apply. A file with
/// several names, such as a hard link, is in no pair.
///
/// - Returns: The right path for each left path. A file is in one pair at most.
func namesakes(left: Set<String>, right: Set<String>, leftPath: String, rightPath: String)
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
func otherForms(of left: Set<String>, in right: Set<String>) -> [String: String] {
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

/// Compares the two files of each pair.
///
/// - Parameters:
///   - pairs: The relative paths of the left and the right file of each pair.
///   - leftPath: The path of the left directory.
///   - rightPath: The path of the right directory.
///   - sizeTolerance: The maximum difference in size. With 0, this compares the content.
///   - sizes: The known sizes of the files.
///   - concurrentReads: The maximum number of pairs to compare at the same time.
/// - Returns: The groups of the pairs, by their left paths.
@concurrent
func comparePairs(
    _ pairs: [Dictionary<String, String>.Element],
    leftPath: String,
    rightPath: String,
    sizeTolerance: Double = 0,
    sizes: FileSizes,
    concurrentReads: Int
) async -> ComparedFiles {
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)
    // The tasks receive indexes and not paths, because this is faster for many pairs
    let statuses = await Array(pairs.indices).traverseAsync(concurrency: concurrentReads) {
        index -> FileStatus in
        let (left, right) = pairs[index]
        let leftFullPath = joinPath(leftBase, left)
        let rightFullPath = joinPath(rightBase, right)
        let known = (sizes.left[left], sizes.right[right])
        return FileStatus(
            isDifferent: sizeTolerance > 0
                ? filesAreSimilarSize(
                    leftFullPath, rightFullPath, tolerance: sizeTolerance, sizes: known
                )
                .map { !$0 }
                : filesAreDifferent(leftFullPath, rightFullPath, sizes: known))
    }
    .get()
    return ComparedFiles(zip(pairs, statuses).lazy.map { ($0.key, $1, nil) })
}
