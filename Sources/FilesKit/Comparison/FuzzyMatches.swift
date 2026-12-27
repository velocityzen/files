import Foundation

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
