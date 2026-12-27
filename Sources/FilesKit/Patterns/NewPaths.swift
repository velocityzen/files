import FP
import Foundation

/// The new paths that patterns give to the files of one folder.
///
/// A file for which there is a pattern is in one of the two dictionaries. Other files are in
/// neither.
struct NewPaths: Sendable {
    /// The new path of each file, by the current path of the file.
    var paths: [String: String] = [:]
    /// The reason why a file has no new path, by the current path of the file.
    var skipped: [String: SkipReason] = [:]
}

/// A closure that receives the progress while the tags of many files are read.
///
/// The first call has zero files read, and the last call has all of them. There are no calls if no
/// file has a pattern.
///
/// - Parameters:
///   - read: The number of files whose tags are already read.
///   - total: The number of files whose tags must be read.
public typealias TagsReadHandler = @Sendable (_ read: Int, _ total: Int) -> Void

/// The number of files between two calls of a ``TagsReadHandler``, for each file that is read at
/// the same time.
///
/// Each group waits for its slowest file, so a small number makes the whole scan slower.
private let filesPerReport = 16

extension PathPatterns {
    /// Finds the new path of each file that has a pattern.
    ///
    /// This reads the tags of these files only. If a path depends on the number of tracks or discs
    /// of an album, it is known only after all files are read.
    ///
    /// - Parameters:
    ///   - files: The paths of the files, relative to `base`.
    ///   - base: The path of the folder that contains the files.
    ///   - isIgnored: Returns `true` for a new path that an ignore pattern matches.
    ///   - concurrentReads: The maximum number of files to read at the same time.
    ///   - onTagsRead: Receives the progress.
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
        // The number of files limits the size of a group, so that the product cannot overflow
        let groupSize = min(max(1, concurrentReads), named.count) * filesPerReport
        for start in stride(from: 0, to: named.count, by: groupSize) {
            let end = min(start + groupSize, named.count)
            // Each result is a value beside its path, so that one failure does not stop the rest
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
    /// Records the new path of a file, or the reason why it has none.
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

/// The result of reading one file.
private enum ReadFile {
    /// The new path, which is already known.
    case newPath(String)
    /// The file, because its new path also depends on other files.
    case file(MediaFile)
}

/// Reads one file and finds its new path, if possible.
///
/// This reads only what the pattern needs. If a pattern uses only the name and the date of a file,
/// also a file with damaged tags gets a new path.
private func read(_ path: String, in base: String, _ pattern: PathPattern) -> Result<
    ReadFile, SkipReason
> {
    MediaFile.read(
        pattern.kind, from: joinPath(base, path), includingTags: pattern.needsTags,
        includingModificationDate: pattern.needsModificationDate
    )
    .mapError(SkipReason.unreadable)
    .flatMap { file in
        pattern.needsBiggestNumbers
            ? .success(.file(file))
            : pattern.path(for: file).map(ReadFile.newPath).mapError(SkipReason.noValue)
    }
}

extension SkipReason: Error {}
