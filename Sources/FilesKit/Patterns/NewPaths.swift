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
    /// The tags of other files are not read. If a path depends on how many tracks or discs there
    /// are, it is worked out after the last file is read.
    @concurrent
    func newPaths(
        of files: Set<String>, in base: String, ignoring isIgnored: @Sendable (String) -> Bool,
        concurrentReads: Int, onTagsRead: TagsReadHandler? = nil
    ) async -> NewPaths {
        let named = files.compactMap { path in pattern(for: path).map { (path, $0) } }
        var found = NewPaths()
        var waiting: [(path: String, pattern: PathPattern, file: MediaFile)] = []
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
                path, pattern -> (String, PathPattern, Result<ReadFile, SkipReason>) in
                (path, pattern, read(path, in: base, pattern))
            }
            .get()
            for (path, pattern, result) in results {
                switch result {
                    case .success(.file(let file)): waiting.append((path, pattern, file))
                    case .success(.newPath(let newPath)):
                        found.add(.success(newPath), for: path, ignoring: isIgnored)
                    case .failure(let reason):
                        found.add(.failure(reason), for: path, ignoring: isIgnored)
                }
            }
            onTagsRead?(end, named.count)
        }
        for (one, file) in zip(waiting, waiting.map(\.file).countedTogether()) {
            found.add(
                one.pattern.path(for: file).mapError(SkipReason.noValue), for: one.path,
                ignoring: isIgnored)
        }
        return found
    }
}

extension NewPaths {
    fileprivate mutating func add(
        _ newPath: Result<String, SkipReason>, for path: String,
        ignoring isIgnored: (String) -> Bool
    ) {
        switch newPath {
            case .success(let newPath) where isIgnored(newPath):
                skipped[path] = .ignoredPath(newPath)
            case .success(let newPath): paths[path] = newPath
            case .failure(let reason): skipped[path] = reason
        }
    }
}

/// What is known after one file is read
private enum ReadFile {
    case newPath(String)
    /// The path depends on other files too
    case file(MediaFile)
}

/// Reads only what the pattern needs: a pattern with nothing but the file's name and date also
/// gives a path to a file whose tags are damaged
private func read(_ path: String, in base: String, _ pattern: PathPattern) -> Result<
    ReadFile, SkipReason
> {
    MediaFile.read(
        pattern.kind, from: joinPath(base, path), withTags: pattern.needsTags,
        withDate: pattern.needsModificationDate
    )
    .mapError(SkipReason.unreadable)
    .flatMap { file in
        pattern.needsBiggestNumbers
            ? .success(.file(file))
            : pattern.path(for: file).map(ReadFile.newPath).mapError(SkipReason.noValue)
    }
}

extension SkipReason: Error {}
