import FP
import Foundation

/// How a file starts. Files of one size, such as raw photos, are often many. Only two that also
/// start the same are read to their ends, so no file is compared with every other one.
private struct FileStart: Hashable {
    let size: Int64
    let hash: UInt64

    /// Enough for the tags at the start of a file, which are what differs between photos
    static let byteCount = 64 * 1024

    init?(of path: String, size: Int64) {
        let file = openForReading(path)
        guard case .success(let data) = file({ $0.readData(count: Self.byteCount) }) else {
            return nil
        }
        self.size = size
        self.hash = byteHash(data)
    }
}

/// The right files with the same content as these left files, by the left's paths. A file that
/// has its own path on the right too gets that one, and otherwise the first by name. A file
/// that can't be read has none: this is a hint for a user, and a copy reports the error.
/// - Parameter rightFiles: The paths to look at, with their sizes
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

/// The start of each file that can be read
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
    /// The right files that no left file is paired with, with their sizes. A comparison that
    /// did not list the right doesn't know them, so the right is listed here.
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
