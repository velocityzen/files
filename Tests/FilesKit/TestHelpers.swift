import Foundation
import HegelTesting

@testable import FilesKit

/// Shared test helpers for FilesKit tests
enum TestHelpers {
    /// Where tests make their directories: `FILES_TEST_TMPDIR` when it is set, so a run can
    /// use another volume, such as one that tells case apart, and the system's otherwise
    static var temporaryDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["FILES_TEST_TMPDIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory
    }

    /// Creates a temporary directory with the specified files
    /// - Parameter files: Dictionary of relative paths to file contents
    /// - Returns: URL of the created temporary directory
    static func createTestDirectory(files: [String: String]) throws -> URL {
        let tempDir = TestHelpers.temporaryDirectory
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
        let tempDir = TestHelpers.temporaryDirectory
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

    /// Whether the volume that holds the test directories can clone files, so a copy on it
    /// with cloning on is a clone
    static var volumeClones: Bool {
        #if canImport(Darwin)
        let values = try? temporaryDirectory.resourceValues(forKeys: [.volumeSupportsFileCloningKey]
        )
        return values?.volumeSupportsFileCloning == true
        #else
        return false
        #endif
    }

    /// Files in a directory whose name marks them as an unfinished copy
    static func leftoverTempFiles(in url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false))
            .filter { $0.contains(temporaryFileMarker) }
    }

    /// The built `files` executable, which sits next to the test bundle
    static var filesExecutable: URL {
        // macOS loads tests from a .xctest bundle, but Linux runs them as an executable
        let bundleURL = Bundle(for: BundleToken.self).bundleURL
        let productsURL =
            bundleURL.pathExtension == "xctest" ? bundleURL.deletingLastPathComponent() : bundleURL
        return productsURL.appendingPathComponent("files")
    }

    private final class BundleToken {}

    /// Runs the `files` executable in `directory` and captures its output. Status reports go
    /// to a temporary file instead of the terminal running the tests, and come back decoded.
    /// `environment` adds to or overrides the inherited variables, `FILES_STATUS` included.
    static func runFiles(
        _ arguments: [String], in directory: URL, environment: [String: String] = [:]
    ) throws -> (status: Int32, stdout: Data, stderr: String, reports: [SentStatus]) {
        let statusLog = TestHelpers.temporaryDirectory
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
        let directory = TestHelpers.temporaryDirectory
            .appendingPathComponent("case-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = FileManager.default.createFile(
            atPath: directory.appendingPathComponent("a").path(percentEncoded: false), contents: nil
        )
        return FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("A").path(percentEncoded: false))
    }()

    /// Whether the volume temporary directories are on takes the two Unicode forms of a name,
    /// such as "\u{E9}" and "e\u{301}", as one name, as APFS does
    static let normalizationInsensitive: Bool = {
        let directory = TestHelpers.temporaryDirectory
            .appendingPathComponent("forms-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = FileManager.default.createFile(
            atPath: directory.appendingPathComponent("\u{E9}").path(percentEncoded: false),
            contents: nil)
        return access(directory.path(percentEncoded: false) + "/e\u{301}", F_OK) == 0
    }()

    /// Whether the volume takes some names that differ as one, by case or by Unicode form.
    /// Only there can a comparison pair two such names.
    static var takesNamesAsOne: Bool {
        caseInsensitive || normalizationInsensitive
    }

    /// The name sync knows a path by: one name for both Unicode forms, as Swift strings
    /// compare, and for both cases on a volume that ignores case
    static func key(_ path: String) -> String {
        caseInsensitive ? path.lowercased() : path
    }

    /// A path's exact spelling, scalar by scalar: two Unicode forms of a name are equal as
    /// strings but are spelled apart
    static func spelled(_ path: String) -> String {
        path.unicodeScalars.map { $0.isASCII ? String($0) : "\\u{\(String($0.value, radix: 16))}" }
            .joined()
    }

    /// The exact spellings of these paths
    static func spellings(_ paths: some Sequence<String>) -> Set<String> {
        Set(paths.map(spelled))
    }

    /// Whether the volume takes two paths as one name
    static func sameOnVolume(_ a: String, _ b: String) -> Bool {
        let (a, b) = caseInsensitive ? (a.lowercased(), b.lowercased()) : (a, b)
        return normalizationInsensitive ? a == b : spelled(a) == spelled(b)
    }

    /// Whether the volume can't hold both paths: one name, or a file where a folder must be
    static func clash(_ a: String, _ b: String) -> Bool {
        let (a, b) = (key(a), key(b))
        return a == b || a.hasPrefix(b + "/") || b.hasPrefix(a + "/")
    }

    /// The name in decomposed Unicode form where the volume takes both forms as one name,
    /// which Foundation on macOS writes every name in, and as it is spelled otherwise
    static func formless(_ name: String) -> String {
        normalizationInsensitive ? name.decomposedStringWithCanonicalMapping : name
    }

    /// The tree by the volume's names for its paths, for a tree whose folders can be spelled
    /// in another case than the model's
    static func byKey(_ tree: Tree) -> [String: String] {
        Dictionary(tree.map { (key($0.key), $0.value) }) { first, _ in first }
    }

    /// Whether a path is inside a folder, as the volume names them
    static func isInside(_ path: String, _ folder: String) -> Bool {
        let components = path.split(separator: "/")
        let depth = folder.split(separator: "/").count
        return components.count > depth
            && sameOnVolume(components.prefix(depth).joined(separator: "/"), folder)
    }

    /// The folders a path is in, outermost first
    static func ancestors(_ path: String) -> [String] {
        let components = path.split(separator: "/")
        return (1..<max(1, components.count)).map { components.prefix($0).joined(separator: "/") }
    }

    /// Whether an empty folder sits where one of these files is, or inside one
    static func facesFile(_ folder: String, _ files: some Sequence<String>) -> Bool {
        files.contains { key($0) == key(folder) || key(folder).hasPrefix(key($0) + "/") }
    }

    struct Pair: Sendable, CustomStringConvertible {
        var left: Tree
        var right: Tree
        /// Folders that hold no file, some holding other such folders
        var leftFolders: Set<String> = []
        var rightFolders: Set<String> = []

        var description: String {
            let folders =
                leftFolders.isEmpty && rightFolders.isEmpty
                ? ""
                : ", left folders: \(leftFolders.sorted()), right folders: \(rightFolders.sorted())"
            return
                "left: \(left.sorted { $0.key < $1.key }), right: \(right.sorted { $0.key < $1.key })\(folders)"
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

    /// The folders among these that can be empty next to the tree's files: none at or inside
    /// a file, nor holding one. Unless `facing` is allowed, none sits where `other` has a
    /// file, or inside one.
    static func emptyFolders(_ paths: [String], in tree: Tree, other: Tree, facing: Bool) -> Set<
        String
    > {
        Set(
            paths.filter { folder in
                !tree.keys.contains { clash($0, folder) }
                    && (facing || !facesFile(folder, other.keys))
            })
    }

    static let content = Gen.element(of: ["", "1", "2", "12"])

    /// Names that differ only in Unicode form. Sync takes them as one name, as Swift strings
    /// compare. A volume that keeps the two forms apart, as Linux's usually do, holds both as
    /// two names, which the models here don't describe, so they are drawn only where the
    /// volume takes them as one. Twice, so that they come up as often as a case variant.
    static let unicodeForms =
        normalizationInsensitive
        ? [["\u{E9}", "e\u{301}", "b"], ["\u{E9}", "e\u{301}", "a"]] : []

    /// Two trees. The right one starts from the left one, each file dropped, kept or changed,
    /// and gets files of its own, some in the left's folders. Each side can have empty
    /// folders. With `clashes`, a file on one side can sit where the other side has a folder,
    /// and names can differ only in case, or in Unicode form where the volume takes both forms
    /// as one name. Without, names can differ only in case where the volume holds both.
    static func pair(clashes: Bool) -> Gen<Pair> {
        Gen { tc in
            let names = try tc.draw(
                .element(
                    of: clashes
                        ? [["a", "A", "b"], ["a", "b"], ["x.txt", "X.TXT", "b", "B"]] + unicodeForms
                        : [["a", "b"], ["a", "b", "c.txt"], ["x", "y.txt", "z"]]
                            + (caseInsensitive ? [] : [["a", "A", "b"]])))
            let path = Gen.array(of: .element(of: names), count: 1...3)
                .map { $0.joined(separator: "/") }
            let left = build(try tc.draw(.array(of: Hegel.zip(path, content), count: 0...6)))
            var rightEntries: [(String, String)] = []
            for (path, content) in left.sorted(by: { $0.key < $1.key }) {
                switch try tc.draw(.int(in: 0...(clashes ? 3 : 2))) {
                    case 0: break
                    case 1: rightEntries.append((path, content))
                    case 2: rightEntries.append((path, try tc.draw(Self.content)))
                    default:
                        // The same path, spelled another way in case or Unicode form
                        let spelled = try path.split(separator: "/").map { component in
                            try tc.draw(
                                .element(
                                    of: names.filter { $0.lowercased() == component.lowercased() }))
                        }
                        rightEntries.append(
                            (
                                spelled.joined(separator: "/"),
                                try tc.draw(.element(of: [content, "2"]))
                            ))
                }
            }
            rightEntries += try tc.draw(.array(of: Hegel.zip(path, content), count: 0...4))
            // Files of the right's own next to the left's, as in a folder both sides share
            let folders = Set(left.keys.map { $0.parentPath })
                .filter { !$0.isEmpty }.sorted()
            if !folders.isEmpty {
                let sibling = Hegel.zip(Gen.element(of: folders), Gen.element(of: names)).map {
                    "\($0)/\($1)"
                }
                rightEntries += try tc.draw(.array(of: Hegel.zip(sibling, content), count: 0...2))
            }
            let right = build(rightEntries, avoiding: clashes ? [:] : left)
            let folderPaths = Gen.array(of: path, count: 0...2)
            return Pair(
                left: left, right: right,
                leftFolders: emptyFolders(
                    try tc.draw(folderPaths), in: left, other: right, facing: clashes),
                rightFolders: emptyFolders(
                    try tc.draw(folderPaths), in: right, other: left, facing: clashes))
        }
    }

    /// Two trees as in ``pair(clashes:)``, in which many files are on both sides with different
    /// contents
    static let conflicts: Gen<Pair> = Gen { tc in
        var pair = try tc.draw(Self.pair(clashes: false))
        for (path, content) in pair.left.sorted(by: { $0.key < $1.key })
        where try tc.draw(.bool(probability: 0.7)) {
            pair.right[path] = content + "3"
            pair.rightFolders = pair.rightFolders.filter { !clash($0, path) }
        }
        return pair
    }

    /// Two trees as in ``pair(clashes:)``, in which the right has a file of its own in a folder
    /// that holds a file of the left
    static let rightOnlyFiles: Gen<Pair> = Gen { tc in
        var pair = try tc.draw(Self.pair(clashes: false))
        let folders = Set(pair.left.keys.map(\.parentPath)).filter { !$0.isEmpty }.sorted()
        if !folders.isEmpty {
            let path = "\(try tc.draw(.element(of: folders)))/own"
            pair.right[path] = try tc.draw(content)
            pair.rightFolders = pair.rightFolders.filter { !clash($0, path) }
        }
        return pair
    }

    /// Writes the tree into a new temporary directory, with these empty folders and
    /// modification dates
    static func write(_ tree: Tree, folders: Set<String> = [], modified: [String: Date] = [:])
        throws -> URL
    {
        let directory = TestHelpers.temporaryDirectory
            .appendingPathComponent("tree-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let root = directory.path(percentEncoded: false)
        for (path, content) in tree.sorted(by: { $0.key < $1.key }) {
            let components = path.split(separator: "/").map(String.init)
            try makeFolders(components.dropLast(), in: root)
            let file = (root as NSString).appendingPathComponent(path)
            try writeFile(file, content)
            if let date = modified[path] {
                var times = [
                    timespec(tv_sec: Int(date.timeIntervalSince1970), tv_nsec: 0),
                    timespec(tv_sec: Int(date.timeIntervalSince1970), tv_nsec: 0),
                ]
                guard utimensat(AT_FDCWD, file, &times, 0) == 0 else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file])
                }
            }
        }
        for folder in folders.sorted() {
            try makeFolders(folder.split(separator: "/").map(String.init), in: root)
        }
        return directory
    }

    // Foundation on macOS writes every name in decomposed Unicode form, so the trees are
    // made with the system calls, which keep each name exactly as it is spelled.

    /// Makes the folders of a path that are not there yet, each spelled as given
    static func makeFolders(_ components: some Collection<String>, in root: String) throws {
        var path = root
        for component in components {
            path = (path as NSString).appendingPathComponent(component)
            guard mkdir(path, 0o755) == 0 || errno == EEXIST else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: path])
            }
        }
    }

    /// Writes a file under the name exactly as spelled
    static func writeFile(_ path: String, _ content: String) throws {
        let descriptor = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: path])
        }
        defer { close(descriptor) }
        try FileHandle(fileDescriptor: descriptor, closeOnDealloc: false).write(
            contentsOf: Data(content.utf8))
    }

    /// The kind of the item at a path in a directory, not following a symbolic link, or nil
    /// when it is inside something other than a folder, such as a link to a folder
    static func kind(_ path: String, in root: String) -> FileAttributeType? {
        var prefix = root
        let components = path.split(separator: "/")
        for (index, component) in components.enumerated() {
            prefix = (prefix as NSString).appendingPathComponent(String(component))
            let type =
                (try? FileManager.default.attributesOfItem(atPath: prefix))?[.type]
                as? FileAttributeType
            if index == components.count - 1 {
                return type
            }
            if type != .typeDirectory {
                return nil
            }
        }
        return nil
    }

    /// The files in a directory, by the names they have on disk, without those whose path has
    /// `marker` in it. Symbolic links, named pipes and what is inside a link to a folder are
    /// not files.
    static func read(_ directory: URL, without marker: String? = nil) throws -> Tree {
        let root = directory.path(percentEncoded: false)
        var tree = Tree()
        for path in try FileManager.default.subpathsOfDirectory(atPath: root)
        where marker.map({ !path.contains($0) }) ?? true && kind(path, in: root) == .typeRegular {
            tree[path] = try String(
                contentsOfFile: (root as NSString).appendingPathComponent(path), encoding: .utf8)
        }
        return tree
    }

    /// The folders in a directory, by the names they have on disk
    static func folders(_ directory: URL) throws -> Set<String> {
        let root = directory.path(percentEncoded: false)
        return Set(
            try FileManager.default.subpathsOfDirectory(atPath: root).filter {
                kind($0, in: root) == .typeDirectory
            })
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
        func prefixes(_ tree: Tree) -> [String] {
            tree.keys.flatMap { path in
                let components = (path as NSString).pathComponents
                return components.indices.map { components[...$0].joined(separator: "/") }
            }
        }
        let (leftPaths, rightPaths) = (prefixes(pair.left), prefixes(pair.right))
        let paths = Array(
            Set(["s", "a", "x", "a/s", "x/s", "a/b", "b/s", "a/a/s"] + leftPaths + rightPaths)
        ).sorted()
        let item = Hegel.zip(Gen.bool(), Gen.element(of: paths))
        // On a volume that ignores case, an item can meet a path of the other side's under
        // another spelling
        let respelled =
            Set(leftPaths.map { $0.uppercased() }).subtracting(leftPaths).map { (true, $0) }
            + Set(rightPaths.map { $0.uppercased() }).subtracting(rightPaths).map { (false, $0) }
        let placed =
            caseInsensitive && !respelled.isEmpty
            ? Gen.oneOf(item, Gen.element(of: respelled.sorted { "\($0)" < "\($1)" })) : item
        return .array(
            of: Hegel.zip(placed, Gen.element(of: Special.allCases))
                .map { SpecialItem(right: $0.0, path: $0.1, kind: $1) },
            count: 0...3)
    }

    /// Places special items where they fit: nothing is at the path on its side, and no
    /// folder on the way is a file on either side. Their targets go in `targets`.
    /// - Returns: The items placed, by side and path
    static func place(
        _ items: [SpecialItem], left: URL, right: URL, targets: URL
    ) throws -> [SpecialItem] {
        let manager = FileManager.default
        try manager.createDirectory(
            at: targets.appendingPathComponent("folder"), withIntermediateDirectories: true)
        try Data("1".utf8).write(to: targets.appendingPathComponent("file"))
        try Data("1".utf8).write(to: targets.appendingPathComponent("folder/y.txt"))
        try Data("2".utf8).write(to: targets.appendingPathComponent("folder/s"))
        var placed: [SpecialItem] = []
        for drawn in items {
            let side = (drawn.right ? right : left).path(percentEncoded: false)
            // The item lands in the folders the side has, by the names they have there
            let item = SpecialItem(
                right: drawn.right, path: spelledOnDisk(drawn.path, in: side), kind: drawn.kind)
            let folders = (item.path as NSString).pathComponents.dropLast().indices.map {
                (item.path as NSString).pathComponents[...$0].joined(separator: "/")
            }
            let fits =
                kind(item.path, in: side) == nil
                && !placed.contains { $0.right == item.right && sameOnVolume($0.path, item.path) }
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
            try manager.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch item.kind {
                case .linkToFile:
                    try manager.createSymbolicLink(
                        at: url, withDestinationURL: targets.appendingPathComponent("file"))
                case .danglingLink:
                    try manager.createSymbolicLink(
                        at: url, withDestinationURL: targets.appendingPathComponent("none"))
                case .linkToFolder:
                    try manager.createSymbolicLink(
                        at: url, withDestinationURL: targets.appendingPathComponent("folder"))
                case .pipe:
                    guard mkfifo(url.path(percentEncoded: false), 0o644) == 0 else {
                        continue
                    }
            }
            placed.append(item)
        }
        return placed
    }

    /// A path by the names its folders have on disk, where they are there
    static func spelledOnDisk(_ path: String, in root: String) -> String {
        var folder = root
        var spelled: [String] = []
        let components = path.split(separator: "/").map(String.init)
        for (index, component) in components.enumerated() {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            let name =
                index < components.count - 1
                ? names.first { sameOnVolume($0, component) } ?? component : component
            spelled.append(name)
            folder = (folder as NSString).appendingPathComponent(name)
        }
        return spelled.joined(separator: "/")
    }

    /// Each special item's kind and link target, to see that nothing changed it
    static func describe(_ items: [SpecialItem], left: URL, right: URL) -> [String] {
        items.map { item in
            let path = (item.right ? right : left).appendingPathComponent(item.path).path(
                percentEncoded: false)
            let type =
                (try? FileManager.default.attributesOfItem(atPath: path))?[.type]
                as? FileAttributeType
            let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
            return
                "\(item.right ? "right" : "left") \(item.path): \(type?.rawValue ?? "missing") \(target ?? "")"
        }
    }

    /// Whether a path is one of these paths or inside one, as the volume names them
    static func isAtOrInside(_ path: String, _ paths: Set<String>) -> Bool {
        paths.contains { key(path) == key($0) || key(path).hasPrefix(key($0) + "/") }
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
