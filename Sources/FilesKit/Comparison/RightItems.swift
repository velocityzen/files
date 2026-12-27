import FP
import Foundation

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
/// - Returns: The groups of the files. A file that is only on the left side is in no group.
@concurrent
func checkLeftFilesInRight(
    leftFiles: Set<String>,
    leftNames: [String: String] = [:],
    leftPath: String,
    rightPath: String,
    ignore: Ignore,
    leftSizes: [String: Int64],
    concurrentReads: Int
) async -> ComparedFiles {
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
    let files = await Array(zip(lookUps, listed)).traverseAsync(concurrency: concurrentReads) {
        relativePath, listedItem -> (path: String, status: FileStatus, rightName: String?) in
        // A path from the list of a right folder has the same spelling on both sides
        let (spelling, kind) =
            listedItem.map { (relativePath, $0.kind) } ?? lookUp(relativePath, in: rightBase)
        switch kind {
            case .file:
                break
            case .other:
                return (relativePath, .blocked, nil)
            case .folder, nil:
                // A right folder does not match a left file
                return (relativePath, .onlyInLeft, nil)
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
            if ignore.shouldIgnore(name) {
                return (relativePath, .onlyInLeft, nil)
            }
            rightName = name
        }

        let isDifferent = filesAreDifferent(
            joinPath(leftBase, leftNames[relativePath] ?? relativePath),
            joinPath(rightBase, rightName ?? relativePath),
            sizes: (leftSizes[relativePath], listedItem?.size)
        )
        return (relativePath, FileStatus(isDifferent: isDifferent), rightName)
    }
    .get()
    return ComparedFiles(files, blocked: blocked)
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
