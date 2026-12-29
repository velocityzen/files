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
    let (left, right) = try await (leftDiff, rightDiff)

    let groups = [\DirectoryDifference.onlyInLeft, \.onlyInRight, \.common, \.modified]
    let leftFiles = Set(groups.flatMap { left[keyPath: $0] })
    let rightFiles = Set(groups.flatMap { right[keyPath: $0] })
    let unchanged = Set(
        groups.flatMap { left[keyPath: $0].intersection(right[keyPath: $0]) })
    return DirectoryDifference(
        onlyInLeft: leftFiles.subtracting(rightFiles),
        onlyInRight: rightFiles.subtracting(leftFiles),
        common: unchanged,
        modified: leftFiles.intersection(rightFiles).subtracting(unchanged))
}

/// Reads a difference from its JSON form.
///
/// - Parameter path: The path of the JSON file.
/// - Throws: ``DirectoryDifferenceError`` if the file cannot be read or is not valid.
@concurrent
private func loadJSONFile(at path: String) async throws -> DirectoryDifference {
    let data = try fileContents(at: path)
        .mapError { DirectoryDifferenceError.accessDenied($0.localizedDescription) }
        .get()
    do {
        return try JSONDecoder().decode(DirectoryDifference.self, from: data)
    } catch {
        throw DirectoryDifferenceError.accessDenied(
            "Could not decode JSON from \(path): \(error)")
    }
}
