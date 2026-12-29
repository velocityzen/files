import Foundation

/// Compares two directories and does not report files that exist only on the right side.
///
/// If only equal names match, this does not list the right directory. It looks for each left file.
@concurrent
func optimizedComparison(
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
        let compared = await checkLeftFilesInRight(
            leftFiles: left.files,
            leftPath: leftPath,
            rightPath: rightPath,
            ignore: ignore,
            leftSizes: left.sizes,
            concurrentReads: concurrentReads
        )

        return DirectoryDifference(
            compared,
            onlyInLeft: left.files.subtracting(compared.matched).excluding(compared.blocked),
            matches: compared.pairs,
            skipped: left.skipped
        )
    }

    // To find similar names, the names of all right files are necessary
    let full = try await fullComparison(
        leftPath: leftPath,
        rightPath: rightPath,
        left: left,
        named: named,
        recursive: recursive,
        ignore: ignore,
        matchPrecision: matchPrecision,
        sizeTolerance: sizeTolerance,
        concurrentReads: concurrentReads
    )

    return DirectoryDifference(
        onlyInLeft: full.onlyInLeft, onlyInRight: [], common: full.common,
        modified: full.modified, matches: full.matches, skipped: full.skipped,
        skipReasons: full.skipReasons)
}

/// Compares two directories and reports files that exist only on the right side in leaf folders.
///
/// A leaf folder is a folder that has files but no subfolders on the left side.
@concurrent
func leafFoldersComparison(
    leftPath: String,
    rightPath: String,
    left: Scan,
    named: DirectoryDifference,
    ignore: Ignore,
    matchPrecision: Double,
    sizeTolerance: Double,
    concurrentReads: Int
) async throws -> DirectoryDifference {
    let leftDirs = Set(left.files.union(named.newPaths.values).flatMap(folders(of:)))
    let rightLeaves = try await scanLeafDirectories(
        at: rightPath,
        leafDirs: leftDirs.subtracting(leftDirs.flatMap(folders(of:))),
        ignore: ignore
    )
    // The search for each left file finds the other right items that are not files
    let filesLeft = left.files.excluding(rightLeaves.skipped)
    let filesInRightLeaves = rightLeaves.files.subtracting(named.rightFiles)
        .clear(of: left.skipped, on: leftPath)

    // The leaf folders contain only some of the files, so look for each left file first
    let found = await checkLeftFilesInRight(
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
    let forms = otherForms(of: filesLeft.subtracting(found.matched), in: filesInRightLeaves)
    let paired = await comparePairs(
        Array(forms), leftPath: leftPath, rightPath: rightPath, sizes: sizes,
        concurrentReads: concurrentReads)
    let exact = found.merging(paired)
    let pairs = found.pairs.merging(forms) { pair, _ in pair }
    let unmatchedLeft = filesLeft.subtracting(exact.matched).excluding(exact.blocked)
    let unmatchedRight = filesInRightLeaves.subtracting(filesLeft).subtracting(pairs.values)

    // Look for similar names among the files that have no match
    let fuzzyMatches =
        matchPrecision < 1.0
        ? await findFuzzyMatches(
            leftFiles: unmatchedLeft, rightFiles: unmatchedRight, threshold: matchPrecision) : [:]
    let fuzzy = await comparePairs(
        Array(fuzzyMatches), leftPath: leftPath, rightPath: rightPath,
        sizeTolerance: sizeTolerance, sizes: sizes, concurrentReads: concurrentReads)

    return DirectoryDifference(
        exact.merging(fuzzy),
        onlyInLeft: unmatchedLeft.subtracting(fuzzyMatches.keys),
        onlyInRight: unmatchedRight.subtracting(fuzzyMatches.values),
        matches: pairs.merging(fuzzyMatches) { pair, _ in pair },
        skipped: left.skipped.union(rightLeaves.skipped)
    )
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
            if ignore.shouldIgnore(relativePath) {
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
}
