import FP
import Foundation

/// Where the files of one side go by their patterns. A file is in one of the two, or, if its
/// kind has no pattern, in neither.
struct NewPaths: Sendable {
    /// The new path of each file, by its own path
    var paths: [String: String] = [:]
    var skipped: [String: SkipReason] = [:]
}

/// Told how many files' tags are read, of how many: first none, then a group at a time, and
/// last all. Not called if no file has a pattern.
public typealias TagsReadHandler = @Sendable (_ read: Int, _ total: Int) -> Void

/// The files whose tags are read between two calls of a `TagsReadHandler`, for each file read at
/// once. The next group waits for the last file of this one, so a small group would cost time.
private let filesPerReport = 16

extension PathPatterns {
    /// Reads the tags of the files that have a pattern, up to `concurrentReads` files at once.
    /// The tags of other files are not read.
    @concurrent
    func newPaths(
        of files: Set<String>, in base: String, ignoring isIgnored: @Sendable (String) -> Bool,
        concurrentReads: Int, onTagsRead: TagsReadHandler? = nil
    ) async -> NewPaths {
        let named = files.compactMap { path in pattern(for: path).map { (path, $0) } }
        var found = NewPaths()
        guard !named.isEmpty else {
            return found
        }
        onTagsRead?(0, named.count)
        // Never more at once than there are files, so the size of a group can't overflow
        let groupSize = min(max(1, concurrentReads), named.count) * filesPerReport
        for start in stride(from: 0, to: named.count, by: groupSize) {
            let end = min(start + groupSize, named.count)
            // Each result is kept beside its path, so one failure doesn't end the others
            let results = await Array(named[start..<end]).traverseAsync(
                concurrency: concurrentReads
            ) {
                path, pattern -> (path: String, newPath: Result<String, SkipReason>) in
                (path, newPath(of: path, in: base, pattern))
            }
            .get()
            for (path, result) in results {
                switch result {
                    case .success(let newPath) where isIgnored(newPath):
                        found.skipped[path] = .ignoredPath(newPath)
                    case .success(let newPath): found.paths[path] = newPath
                    case .failure(let reason): found.skipped[path] = reason
                }
            }
            onTagsRead?(end, named.count)
        }
        return found
    }
}

/// Reads only what the pattern needs: a pattern with nothing but the file's name and date also
/// gives a path to a file whose tags are damaged
private func newPath(of path: String, in base: String, _ pattern: PathPattern) -> Result<
    String, SkipReason
> {
    let fullPath = joinPath(base, path)
    let modified =
        pattern.needsModificationDate
        ? (try? fileAttributes(at: fullPath).get())?.modificationDate : nil
    let tags =
        pattern.needsTags
        ? MediaTags.read(pattern.kind, from: fullPath) : .success(.none(of: pattern.kind))
    return tags.mapError(SkipReason.unreadable).flatMap { tags in
        pattern.path(
            for: MediaFile(
                name: (path as NSString).lastPathComponent, modified: modified, tags: tags)
        )
        .mapError(SkipReason.noValue)
    }
}

extension SkipReason: Error {}
