import FP
import Foundation

/// The size of a file and a hash of its first bytes.
///
/// Many files can have the same size, such as raw photos from one camera. This finds the few files
/// that also start with the same bytes. Only those files are then compared completely.
private struct FileStart: Hashable {
    let size: Int64
    let hash: UInt64

    /// The number of bytes to hash. They include the tags of a photo, which are often different.
    static let byteCount = 64 * 1024

    /// Reads the start of a file. The result is `nil` if the file cannot be read.
    init?(of path: String, size: Int64) {
        let file = openForReading(path)
        guard case .success(let data) = file({ $0.readData(count: Self.byteCount) }) else {
            return nil
        }
        self.size = size
        self.hash = byteHash(data)
    }
}

/// Finds files on the right side that have the same content as files on the left side.
///
/// If several right files have the same content, this prefers the one with the same path as the
/// left file, and then the first one by name. Files that cannot be read are not in the result,
/// because it is only a hint for the user. A later copy reports the error.
///
/// - Parameters:
///   - leftFiles: The relative paths of the left files.
///   - leftBase: The path of the left directory.
///   - rightFiles: The relative paths of the right files to compare, with their sizes.
///   - rightBase: The path of the right directory.
///   - concurrentReads: The maximum number of files to read at the same time.
/// - Returns: The relative path of the right file for each left file that has a copy.
@concurrent
func existingCopies(
    of leftFiles: [String], in leftBase: String, among rightFiles: [String: Int64],
    in rightBase: String, concurrentReads: Int
) async -> [String: String] {
    let sizes = Dictionary(
        leftFiles.compactMap { path -> (String, Int64)? in
            guard case .success(let attributes) = fileAttributes(at: joinPath(leftBase, path)),
                attributes.size > 0
            else {
                return nil
            }
            return (path, attributes.size)
        }, uniquingKeysWith: { first, _ in first })
    let leftSizes = Set(sizes.values)
    let rightSizes = rightFiles.filter { leftSizes.contains($0.value) }
    let sharedSizes = Set(rightSizes.values)

    let rightStarts = await starts(
        of: rightSizes, in: rightBase, concurrentReads: concurrentReads)
    let candidates = Dictionary(grouping: rightStarts.keys.sorted()) { rightStarts[$0] }
    let leftStarts = await starts(
        of: sizes.filter { sharedSizes.contains($0.value) }, in: leftBase,
        concurrentReads: concurrentReads)

    let copies = await Array(leftStarts).traverseAsync(concurrency: concurrentReads) {
        path, start -> (String, String)? in
        let others = candidates[start] ?? []
        let own = others.filter { $0 == path }
        return (own + others.filter { $0 != path })
            .first { other in
                let isSame = fileContentsEqual(joinPath(leftBase, path), joinPath(rightBase, other))
                return (try? isSame.get()) == true
            }
            .map { (path, $0) }
    }
    .get()
    return Dictionary(copies.compactMap(\.self), uniquingKeysWith: { first, _ in first })
}

/// Reads the start of each file. Files that cannot be read are not in the result.
private func starts(
    of files: [String: Int64], in base: String, concurrentReads: Int
) async -> [String: FileStart] {
    let starts = await Array(files).traverseAsync(concurrency: concurrentReads) {
        path, size -> (String, FileStart)? in
        FileStart(of: joinPath(base, path), size: size).map { (path, $0) }
    }
    .get()
    return Dictionary(starts.compactMap(\.self), uniquingKeysWith: { first, _ in first })
}

extension DirectoryDifference {
    /// Finds the right files that do not belong to any left file.
    ///
    /// - Parameters:
    ///   - rightBase: The path of the right directory.
    ///   - knowsAll: Pass `true` if this difference already contains all right files. If it does
    ///     not, this function lists the right directory.
    ///   - recursive: Pass `true` to include subdirectories.
    ///   - ignore: The rules for the files to ignore.
    /// - Returns: The relative paths of the files, with their sizes.
    func rightOnlySizes(
        in rightBase: String, knowsAll: Bool, recursive: Bool, ignore: Ignore
    ) async -> Result<[String: Int64], DirectoryDifferenceError> {
        if knowsAll {
            let sizes = onlyInRight.compactMap { path in
                (try? fileAttributes(at: joinPath(rightBase, path)).get()).map { (path, $0.size) }
            }
            return .success(Dictionary(sizes, uniquingKeysWith: { first, _ in first }))
        }
        do {
            let right = try await scanDirectory(at: rightBase, recursive: recursive, ignore: ignore)
            let paired = Set(rightFiles)
            return .success(right.sizes.filter { !paired.contains($0.key) })
        } catch let error as DirectoryDifferenceError {
            return .failure(error)
        } catch {
            return .failure(.accessDenied(error.localizedDescription))
        }
    }
}
