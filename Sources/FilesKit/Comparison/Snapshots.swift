import FP
import Foundation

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
