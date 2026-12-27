import FP
import Foundation

/// The default number of pairs of files to compare at the same time.
///
/// This is a good value for an SSD, where more reads at the same time are not faster. On a network
/// volume, a larger number can be faster, because each read waits for the server.
public let defaultConcurrentReads = 4

/// The known sizes of the files on both sides, by their relative paths.
struct FileSizes: Sendable {
    var left: [String: Int64] = [:]
    var right: [String: Int64] = [:]
}

/// Compares the files that have the same path on both sides.
///
/// - Parameters:
///   - files: The relative paths of files that exist on both sides.
///   - leftPath: The path of the left directory.
///   - rightPath: The path of the right directory.
///   - sizes: The known sizes of the files.
///   - concurrentReads: The maximum number of files to compare at the same time.
@concurrent
func compareFiles(
    _ files: Set<String>,
    leftPath: String,
    rightPath: String,
    sizes: FileSizes,
    concurrentReads: Int
) async -> ComparedFiles {
    let leftBase = absolutePath(leftPath)
    let rightBase = absolutePath(rightPath)
    let paths = Array(files)
    let statuses = await paths.traverseAsync(concurrency: concurrentReads) {
        relativePath -> FileStatus in
        FileStatus(
            isDifferent: filesAreDifferent(
                joinPath(leftBase, relativePath), joinPath(rightBase, relativePath),
                sizes: (sizes.left[relativePath], sizes.right[relativePath])
            ))
    }
    .get()
    return ComparedFiles(zip(paths, statuses).lazy.map { ($0, $1, nil) })
}

/// Returns `true` if two files have different content.
///
/// This compares the sizes first and reads the files only if the sizes are equal. It blocks the
/// thread, so call it only from `@concurrent` code.
///
/// - Parameters:
///   - path1: The path of the first file.
///   - path2: The path of the second file.
///   - sizes: The sizes of the files, if they are known.
func filesAreDifferent(
    _ path1: String, _ path2: String, sizes: (Int64?, Int64?) = (nil, nil)
) -> Result<Bool, FileSystemError> {
    flatten(fileSize(at: path1, known: sizes.0), fileSize(at: path2, known: sizes.1))
        .flatMap { left, right in
            left != right
                ? .success(true) : fileContentsEqual(path1, path2).map { equal in !equal }
        }
}

/// Returns the known size of a file, or reads it if it is not known.
func fileSize(at path: String, known: Int64?) -> Result<Int64, FileSystemError> {
    known.map { .success($0) } ?? fileAttributes(at: path).map(\.size)
}

/// Returns `true` if the difference in size between two files is within the tolerance.
///
/// - Parameters:
///   - left: The path of the first file.
///   - right: The path of the second file.
///   - tolerance: The maximum difference, as a part of the smaller size.
///   - sizes: The sizes of the files, if they are known.
func filesAreSimilarSize(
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

            // This rounds only once, so the result is equal to the number that the user typed for
            // the same ratio, such as 0.57 for 100 and 157 bytes. `100 * 0.57` is not exact. It
            // gives 56.99999999999999.
            return Double(max(left, right) - min(left, right)) / Double(min(left, right))
                <= tolerance
        }
}
