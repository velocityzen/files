import Foundation
import HegelTesting

@testable import FilesKit

/// Shared test helpers for FilesKit tests
enum TestHelpers {

    /// Creates a temporary directory with the specified files
    /// - Parameter files: Dictionary of relative paths to file contents
    /// - Returns: URL of the created temporary directory
    static func createTestDirectory(files: [String: String]) throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        for (path, content) in files {
            let fileURL = tempDir.appendingPathComponent(path)
            let dirURL = fileURL.deletingLastPathComponent()

            // Create subdirectories if needed
            try FileManager.default.createDirectory(
                at: dirURL, withIntermediateDirectories: true)

            try content.write(to: fileURL, atomically: true, encoding: .utf8)
        }

        return tempDir
    }

    /// Cleans up a test directory
    /// - Parameter url: URL of the directory to remove
    static func cleanupTestDirectory(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    /// Creates a test file with a specific modification date
    /// - Parameters:
    ///   - url: URL where to create the file
    ///   - content: Content of the file
    ///   - modificationDate: Modification date to set
    static func createFile(at url: URL, content: String, modificationDate: Date) throws {
        let dirURL = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dirURL, withIntermediateDirectories: true)

        try content.write(to: url, atomically: true, encoding: .utf8)

        try FileManager.default.setAttributes(
            [.modificationDate: modificationDate],
            ofItemAtPath: url.path(percentEncoded: false)
        )
    }

    /// Reads the content of a file
    /// - Parameter url: URL of the file to read
    /// - Returns: Content of the file as a string
    static func readFile(at url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// Checks if a file exists at the given path
    /// - Parameter url: URL of the file to check
    /// - Returns: True if the file exists
    static func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    /// Gets the modification date of a file
    /// - Parameter url: URL of the file
    /// - Returns: Modification date of the file
    static func getModificationDate(of url: URL) throws -> Date {
        let attrs = try FileManager.default.attributesOfItem(
            atPath: url.path(percentEncoded: false))
        guard let date = attrs[.modificationDate] as? Date else {
            throw CocoaError(.fileReadUnknown)
        }
        return date
    }

    /// Creates a JSON file from a DirectoryDifference
    /// - Parameter diff: The DirectoryDifference to serialize
    /// - Returns: Path to the created JSON file
    static func createJSONFile(diff: DirectoryDifference) throws -> String {
        let tempDir = FileManager.default.temporaryDirectory
        let jsonFile = tempDir.appendingPathComponent(UUID().uuidString + ".json")

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let jsonData = try encoder.encode(diff)

        try jsonData.write(to: jsonFile)

        return jsonFile.path(percentEncoded: false)
    }

    /// Creates two JSON comparison files for testing
    /// - Parameters:
    ///   - left: Left DirectoryDifference
    ///   - right: Right DirectoryDifference
    /// - Returns: Tuple of (leftFilePath, rightFilePath)
    static func createJSONComparisonFiles(
        left: DirectoryDifference,
        right: DirectoryDifference
    ) throws -> (String, String) {
        let leftFile = try createJSONFile(diff: left)
        let rightFile = try createJSONFile(diff: right)
        return (leftFile, rightFile)
    }

    /// Collects every result from a sync stream
    static func collect(_ stream: AsyncStream<OperationResult>) async -> [OperationResult] {
        var results: [OperationResult] = []
        for await result in stream {
            results.append(result)
        }
        return results
    }

    /// Files in a directory whose name marks them as an unfinished copy
    static func leftoverTempFiles(in url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false))
            .filter { $0.contains(temporaryFileMarker) }
    }

    /// The built `files` executable, which sits next to the test bundle
    static var filesExecutable: URL {
        // macOS loads tests from a .xctest bundle; Linux runs them as an executable
        let bundleURL = Bundle(for: BundleToken.self).bundleURL
        let productsURL =
            bundleURL.pathExtension == "xctest" ? bundleURL.deletingLastPathComponent() : bundleURL
        return productsURL.appendingPathComponent("files")
    }

    private final class BundleToken {}

    /// Runs the `files` executable in `directory` and captures its output. Status reports go
    /// to a temporary file instead of the terminal running the tests, and come back decoded;
    /// `environment` adds to or overrides the inherited variables, `FILES_STATUS` included.
    static func runFiles(
        _ arguments: [String], in directory: URL, environment: [String: String] = [:]
    ) throws -> (status: Int32, stdout: Data, stderr: String, reports: [SentStatus]) {
        let statusLog = FileManager.default.temporaryDirectory
            .appendingPathComponent("files-status-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: statusLog) }

        let process = Process()
        process.executableURL = filesExecutable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment
            .merging(["FILES_STATUS": statusLog.path(percentEncoded: false)]) { $1 }
            .merging(environment) { $1 }

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        let errors = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let reports = (try? String(contentsOf: statusLog, encoding: .utf8)).map(SentStatus.decode)
        return (
            process.terminationStatus, output, String(decoding: errors, as: UTF8.self),
            reports ?? []
        )
    }
}

/// A Program Status Protocol report the `files` executable sent, decoded
struct SentStatus: Equatable, CustomStringConvertible {
    var state: String
    var message: String?
    var progress: Int?
    var app: String?

    init(_ state: String, _ message: String? = nil, progress: Int? = nil, app: String? = "files") {
        self.state = state
        self.message = message
        self.progress = progress
        self.app = app
    }

    var description: String {
        "\(state)\(progress.map { " \($0)%" } ?? ""): \(message ?? "")"
    }

    /// Every `ESC ] 7501 ; key=value:… ESC \` sequence in the text; `msg` is base64
    static func decode(_ text: String) -> [SentStatus] {
        text.components(separatedBy: "\u{1B}]7501;").dropFirst().map { sequence in
            let fields = Dictionary(
                sequence.replacing("\u{1B}\\", with: "").split(separator: ":").map { pair in
                    let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                    return (parts[0], parts.count > 1 ? parts[1] : "")
                },
                uniquingKeysWith: { $1 })
            return SentStatus(
                fields["state"] ?? "",
                fields["msg"].flatMap { Data(base64Encoded: $0) }.map {
                    String(decoding: $0, as: UTF8.self)
                },
                progress: fields["progress"].flatMap { Int($0) },
                app: fields["app"])
        }
    }
}

/// Generated directory trees for the comparison and sync properties: small names, so the two
/// sides share many paths, and contents from a few values, so shared files are often equal.
enum Trees {
    /// Relative path to contents
    typealias Tree = [String: String]

    /// Whether the volume temporary directories are on ignores case, as macOS's usually does
    static let caseInsensitive: Bool = {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("case-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        FileManager.default.createFile(
            atPath: directory.appendingPathComponent("a").path(percentEncoded: false), contents: nil)
        return FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("A").path(percentEncoded: false))
    }()

    /// The name the volume knows a path by
    static func key(_ path: String) -> String {
        caseInsensitive ? path.lowercased() : path
    }

    /// Whether the volume can't hold both paths: one name, or a file where a folder must be
    static func clash(_ a: String, _ b: String) -> Bool {
        let (a, b) = (key(a), key(b))
        return a == b || a.hasPrefix(b + "/") || b.hasPrefix(a + "/")
    }

    struct Pair: Sendable, CustomStringConvertible {
        var left: Tree
        var right: Tree

        var description: String {
            "left: \(left.sorted { $0.key < $1.key }), right: \(right.sorted { $0.key < $1.key })"
        }
    }

    /// Adds files in order, skipping any the tree can't hold next to the ones before, or that
    /// clash with `other` other than by being the same path
    static func build(_ entries: [(String, String)], avoiding other: Tree = [:]) -> Tree {
        entries.reduce(into: Tree()) { tree, entry in
            let (path, content) = entry
            guard !tree.keys.contains(where: { clash($0, path) }),
                !other.keys.contains(where: { $0 != path && clash($0, path) })
            else {
                return
            }
            tree[path] = content
        }
    }

    static let content = Gen.element(of: ["", "1", "2", "12"])

    /// Two trees. The right one starts from the left one, each file dropped, kept or changed,
    /// and gets files of its own, some in the left's folders. With `clashes`, a file on one side can sit where the other
    /// side has a folder, and with `caseVariants` too, names can differ only in case.
    static func pair(clashes: Bool, caseVariants: Bool = true) -> Gen<Pair> {
        Gen { tc in
            let names = try tc.draw(
                .element(
                    of: !clashes
                        ? [["a", "b"], ["a", "b", "c.txt"], ["x", "y.txt", "z"]]
                        : caseVariants
                            ? [["a", "A", "b"], ["a", "b"], ["x.txt", "X.TXT", "b", "B"]]
                            : [["a", "b"], ["a", "b", "c.txt"]]))
            let path = Gen.array(of: .element(of: names), count: 1...3)
                .map { $0.joined(separator: "/") }
            let left = build(try tc.draw(.array(of: Hegel.zip(path, content), count: 0...6)))
            var rightEntries: [(String, String)] = []
            for (path, content) in left.sorted(by: { $0.key < $1.key }) {
                switch try tc.draw(.int(in: 0...2)) {
                    case 0: break
                    case 1: rightEntries.append((path, content))
                    default: rightEntries.append((path, try tc.draw(Self.content)))
                }
            }
            rightEntries += try tc.draw(.array(of: Hegel.zip(path, content), count: 0...4))
            // Files of the right's own next to the left's, as in a folder both sides share
            let folders = Set(left.keys.map { ($0 as NSString).deletingLastPathComponent })
                .filter { !$0.isEmpty }.sorted()
            if !folders.isEmpty {
                let sibling = Hegel.zip(Gen.element(of: folders), Gen.element(of: names)).map { "\($0)/\($1)" }
                rightEntries += try tc.draw(.array(of: Hegel.zip(sibling, content), count: 0...2))
            }
            return Pair(left: left, right: build(rightEntries, avoiding: clashes ? [:] : left))
        }
    }

    /// Writes the tree into a new temporary directory, with these modification dates
    static func write(_ tree: Tree, modified: [String: Date] = [:]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tree-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (path, content) in tree.sorted(by: { $0.key < $1.key }) {
            let url = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
            if let date = modified[path] {
                try FileManager.default.setAttributes(
                    [.modificationDate: date], ofItemAtPath: url.path(percentEncoded: false))
            }
        }
        return directory
    }

    /// The kind of the item at a path in a directory, not following a symbolic link, or nil
    /// when it is inside something other than a folder, such as a link to a folder
    static func kind(_ path: String, in root: String) -> FileAttributeType? {
        var prefix = root
        let components = path.split(separator: "/")
        for (index, component) in components.enumerated() {
            prefix = (prefix as NSString).appendingPathComponent(String(component))
            let type = (try? FileManager.default.attributesOfItem(atPath: prefix))?[.type] as? FileAttributeType
            if index == components.count - 1 {
                return type
            }
            if type != .typeDirectory {
                return nil
            }
        }
        return nil
    }

    /// The files in a directory, by the names they have on disk. Symbolic links, named pipes
    /// and what is inside a link to a folder are not files.
    static func read(_ directory: URL) throws -> Tree {
        let root = directory.path(percentEncoded: false)
        var tree = Tree()
        for path in try FileManager.default.subpathsOfDirectory(atPath: root)
        where kind(path, in: root) == .typeRegular {
            tree[path] = try String(contentsOfFile: (root as NSString).appendingPathComponent(path), encoding: .utf8)
        }
        return tree
    }

    /// The folders in a directory, by the names they have on disk
    static func folders(_ directory: URL) throws -> Set<String> {
        let root = directory.path(percentEncoded: false)
        return Set(
            try FileManager.default.subpathsOfDirectory(atPath: root).filter { kind($0, in: root) == .typeDirectory })
    }

    /// An item that is neither a file nor a folder
    enum Special: Sendable, CaseIterable, CustomStringConvertible {
        case linkToFile, danglingLink, linkToFolder, pipe

        var description: String {
            switch self {
                case .linkToFile: "linkToFile"
                case .danglingLink: "danglingLink"
                case .linkToFolder: "linkToFolder"
                case .pipe: "pipe"
            }
        }
    }

    /// A special item on one side
    struct SpecialItem: Sendable, CustomStringConvertible {
        var right: Bool
        var path: String
        var kind: Special

        var description: String { "\(right ? "right" : "left") \(path): \(kind)" }
    }

    /// Items to place on either side, at paths that meet the trees' files and folders: the
    /// left's file paths and their folders among them
    static func specials(near pair: Pair) -> Gen<[SpecialItem]> {
        let leftPaths = pair.left.keys.flatMap { path in
            let components = (path as NSString).pathComponents
            return components.indices.map { components[...$0].joined(separator: "/") }
        }
        let paths = Array(Set(["s", "a", "x", "a/s", "x/s", "a/b", "b/s", "a/a/s"] + leftPaths)).sorted()
        return .array(
            of: Hegel.zip(Gen.bool(), Gen.element(of: paths), Gen.element(of: Special.allCases))
                .map { SpecialItem(right: $0, path: $1, kind: $2) },
            count: 0...3)
    }

    /// Places special items where they fit: nothing is at the path on its side, and no
    /// folder on the way is a file on either side. Their targets go in `targets`.
    /// - Returns: The items placed, by side and path
    static func place(
        _ items: [SpecialItem], left: URL, right: URL, targets: URL
    ) throws -> [SpecialItem] {
        let manager = FileManager.default
        try manager.createDirectory(at: targets.appendingPathComponent("folder"), withIntermediateDirectories: true)
        try Data("1".utf8).write(to: targets.appendingPathComponent("file"))
        try Data("1".utf8).write(to: targets.appendingPathComponent("folder/y.txt"))
        try Data("2".utf8).write(to: targets.appendingPathComponent("folder/s"))
        var placed: [SpecialItem] = []
        for item in items {
            let side = (item.right ? right : left).path(percentEncoded: false)
            let folders = (item.path as NSString).pathComponents.dropLast().indices.map {
                (item.path as NSString).pathComponents[...$0].joined(separator: "/")
            }
            let fits =
                kind(item.path, in: side) == nil
                && !placed.contains { $0.right == item.right && $0.path == item.path }
                && folders.allSatisfy { folder in
                    [left, right].allSatisfy {
                        let type = kind(folder, in: $0.path(percentEncoded: false))
                        return type == nil || type == .typeDirectory
                    }
                }
            guard fits else {
                continue
            }
            let url = URL(fileURLWithPath: (side as NSString).appendingPathComponent(item.path))
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch item.kind {
                case .linkToFile:
                    try manager.createSymbolicLink(at: url, withDestinationURL: targets.appendingPathComponent("file"))
                case .danglingLink:
                    try manager.createSymbolicLink(at: url, withDestinationURL: targets.appendingPathComponent("none"))
                case .linkToFolder:
                    try manager.createSymbolicLink(at: url, withDestinationURL: targets.appendingPathComponent("folder"))
                case .pipe:
                    guard mkfifo(url.path(percentEncoded: false), 0o644) == 0 else {
                        continue
                    }
            }
            placed.append(item)
        }
        return placed
    }

    /// Each special item's kind and link target, to see that nothing changed it
    static func describe(_ items: [SpecialItem], left: URL, right: URL) -> [String] {
        items.map { item in
            let path = (item.right ? right : left).appendingPathComponent(item.path).path(percentEncoded: false)
            let type = (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
            let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
            return "\(item.right ? "right" : "left") \(item.path): \(type?.rawValue ?? "missing") \(target ?? "")"
        }
    }

    /// Whether a path is one of these paths or inside one
    static func isAtOrInside(_ path: String, _ paths: Set<String>) -> Bool {
        paths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// The contents at a path, found the way the volume finds it
    static func contents(at path: String, in directory: URL) -> String? {
        try? String(
            contentsOfFile: directory.appendingPathComponent(path).path(percentEncoded: false),
            encoding: .utf8)
    }

    /// The files a scan sees: top-level only unless recursive, and none that `ignore` hides,
    /// itself or through a folder it is in
    static func visible(_ tree: Tree, recursive: Bool, ignore: Ignore) -> Tree {
        tree.filter { path, _ in
            let components = path.split(separator: "/").map(String.init)
            guard recursive || components.count == 1 else {
                return false
            }
            let folders = (1..<max(1, components.count)).map {
                components.prefix($0).joined(separator: "/")
            }
            return !ignore.shouldIgnore(path, isDirectory: false)
                && !folders.contains { ignore.shouldIgnore($0, isDirectory: true) }
        }
    }

    static let ignorePatterns = Gen.element(of: [[], ["b"], ["*.txt"], ["a/"], ["b/**", "!b/a"]])
}
