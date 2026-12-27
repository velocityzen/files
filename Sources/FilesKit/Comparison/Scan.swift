import FP
import Foundation

/// The content of a directory. All paths are relative to it.
struct Scan {
    var files = Set<String>()
    /// The items that are not part of the comparison, such as symbolic links.
    var skipped = Set<String>()
    /// The folders that cannot be listed, each with the reason.
    ///
    /// They are also in ``skipped``. The comparison must not treat such a folder as empty, because
    /// a sync with deletions then deletes the files on the other side.
    var closed: [String: String] = [:]
    /// The sizes of the files, so that the comparison does not have to read them again.
    var sizes: [String: Int64] = [:]

    /// The reasons for the folders on the right side that cannot be listed.
    var closedReasons: [String: SkipReason] {
        closed.mapValues { .closedFolder($0, hasPatterns: false) }
    }

    /// Returns the scan without the files that have a new path from a pattern.
    func without(_ named: DirectoryDifference) -> Scan {
        guard !named.newPaths.isEmpty || !named.skipped.isEmpty else {
            return self
        }
        var scan = self
        scan.files = files.filter { named.newPaths[$0] == nil && !named.skipped.contains($0) }
        return scan
    }
}

/// The attributes to read for each item in a directory.
///
/// This is one constant, because a new set for each item is slow.
let scannedKeys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]

/// Lists all files in a directory.
///
/// - Parameters:
///   - path: The path of the directory.
///   - recursive: Pass `true` to include subdirectories.
///   - ignore: The rules for the files to ignore.
/// - Throws: ``DirectoryDifferenceError`` if the directory itself cannot be listed. A subdirectory
///   that cannot be listed is not an error. It is in ``Scan/closed``.
@concurrent
func scanDirectory(at path: String, recursive: Bool, ignore: Ignore)
    async throws -> Scan
{
    let baseURL = URL(fileURLWithPath: path)

    return try await Task.detached {
        var failures: [(url: URL, problem: String)] = []
        let enumerator = try directoryEnumerator(
            at: baseURL,
            includingPropertiesForKeys: Array(scannedKeys),
            options: recursive ? [] : [.skipsSubdirectoryDescendants],
            onError: { failures.append(($0, readingProblem($1))) }
        )
        .mapError { _ in DirectoryDifferenceError.accessDenied(path) }
        .get()

        let root = ScanRoot(baseURL)
        var scan = Scan()

        while let fileURL = enumerator.nextObject() as? URL {
            let resourceValues = try fileURL.resourceValues(forKeys: scannedKeys)
            let relativePath = root.relativePath(of: fileURL)

            if resourceValues.isDirectory == true {
                // As with a .gitignore file, everything in an ignored directory is also ignored
                if ignore.ignoresItem(at: relativePath, isDirectory: true) {
                    enumerator.skipDescendants()
                }
            } else if ignore.ignoresItem(at: relativePath, isDirectory: false) {
                continue
            } else if resourceValues.isRegularFile == true {
                scan.files.insert(relativePath)
                scan.sizes[relativePath] = resourceValues.fileSize.map(Int64.init)
            } else {
                // A symbolic link or a named pipe. A read of a named pipe can wait forever.
                scan.skipped.insert(relativePath)
            }
        }

        for (url, problem) in failures {
            // A volume can disappear while the scan runs
            guard !root.isRoot(url) else {
                throw DirectoryDifferenceError.accessDenied(
                    "\(path) cannot be listed: \(problem)")
            }
            scan.closed[root.relativePath(of: url)] = problem
        }
        if !scan.closed.isEmpty {
            // The scan can find some files of a folder before the error occurs, so remove them
            scan.skipped.formUnion(scan.closed.keys)
            scan.files = scan.files.excluding(Set(scan.closed.keys))
        }
        return scan
    }.value
}

/// Returns the standardized path of a URL, without a slash at the end.
private func standardizedPath(of url: URL) -> String {
    var path = url.standardizedFileURL.path(percentEncoded: false)
    if path.hasSuffix("/") {
        path = String(path.dropLast())
    }
    return path
}

/// The directory at which a scan starts. It makes the relative paths of the items.
struct ScanRoot {
    /// The possible starts of the path of an item, each with a slash at the end.
    ///
    /// The enumerator on macOS uses the path without symbolic links. On other platforms, it uses
    /// the path that it was given.
    let prefixes: [String]
    let standardizedPath: String

    init(_ url: URL) {
        let path = url.path(percentEncoded: false)
        self.prefixes = [canonicalPath(path), path].compactMap(\.self)
            .map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        self.standardizedPath = FilesKit.standardizedPath(of: url)
    }

    /// Returns `true` if the URL is the directory itself.
    func isRoot(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        return prefixes.contains(path.hasSuffix("/") ? path : path + "/")
            || FilesKit.standardizedPath(of: url) == standardizedPath
    }

    /// Returns the path of an item, relative to the directory.
    ///
    /// This removes the start of the path as text. It standardizes the URL only if the path has no
    /// known start, because this reads the disk twice for each item.
    func relativePath(of url: URL) -> String {
        let path = url.path(percentEncoded: false)
        // A loop is faster here than a closure, which retains `path` for each item
        for prefix in prefixes where path.hasPrefix(prefix) {
            // The URL of a directory has a slash at the end
            let relative = path.dropFirst(prefix.count)
            return String(relative.hasSuffix("/") ? relative.dropLast() : relative)
        }

        let standardized = FilesKit.standardizedPath(of: url)
        if standardized.hasPrefix(standardizedPath + "/") {
            return String(standardized.dropFirst(standardizedPath.count + 1))
        }
        return url.lastPathComponent
    }
}

extension Set<String> {
    /// Returns the paths that are not at or inside a skipped item of the other side.
    ///
    /// An item can have a different spelling on the other side, so this also asks the volume there.
    ///
    /// - Parameters:
    ///   - skipped: The relative paths of the skipped items.
    ///   - otherSide: The path of the directory that contains these items.
    func clear(of skipped: Set<String>, on otherSide: String) -> Set<String> {
        let paths = excluding(skipped)
        guard !skipped.isEmpty else {
            return paths
        }
        // Only the volume knows whether two spellings are the same item. Ask it only about paths
        // that are equal without their letter case and Unicode form, because this is slow.
        let folded = Set(skipped.map(Self.folded))
        let candidates = paths.filter { path in
            (folders(of: path) + [path]).contains { folded.contains(Self.folded($0)) }
        }
        guard !candidates.isEmpty else {
            return paths
        }
        let base = absolutePath(otherSide)
        let among = Set(candidates.flatMap { folders(of: $0) + [$0] })
        // `otherItems` does not find folders that cannot be listed, so compare the identities too
        let items = Set<ItemIdentity>(skipped.compactMap { itemIdentity(at: joinPath(base, $0)) })
        let named = among.filter { path in
            itemIdentity(at: joinPath(base, path)).map(items.contains) ?? false
        }
        return paths.excluding(otherItems(among: among, in: base).union(named))
    }

    /// Returns a form of a path that is the same for all letter cases.
    ///
    /// Swift strings with different Unicode forms are already equal.
    private static func folded(_ path: String) -> String {
        path.folding(options: .caseInsensitive, locale: nil)
    }

    /// Returns the paths that are not at or inside one of the skipped paths.
    func excluding(_ skipped: Set<String>) -> Set<String> {
        guard !skipped.isEmpty else {
            return self
        }
        return filter { path in
            var folder = Substring(path)
            while true {
                if skipped.contains(String(folder)) {
                    return false
                }
                guard let slash = folder.lastIndex(of: "/") else {
                    return true
                }
                folder = folder[..<slash]
            }
        }
    }
}

/// Returns the paths of items that are not files or folders, such as symbolic links.
func otherItems(among paths: Set<String>, in base: String) -> Set<String> {
    paths.filter { itemKind(at: joinPath(base, $0)) == .other }
}
