import Foundation

/// Two directories to compare, for benchmarks.
///
/// Each file has 4 KB, and each folder has ten files. The files are of these kinds:
///
/// - 80 percent are the same on both sides.
/// - 10 percent have the same size but a different last byte.
/// - 10 percent have a similar name on the right side, with two letters in the wrong order.
///
/// If ``everyNameDiffers`` is `true`, no name exists on both sides. Half of the right files have a
/// similar name, and the others have a completely different name. Fuzzy matching must then compare
/// each left name with each right name.
///
/// Create the files in the setup of a benchmark and remove them in its teardown.
public struct DirectoryFixture: Sendable {
    /// The path of the temporary folder.
    public let root: String
    /// The number of files on each side.
    public let count: Int
    /// A Boolean value that indicates whether all names are different on the two sides.
    public let everyNameDiffers: Bool

    /// The path of the left directory.
    public var left: String { root + "/left" }
    /// The path of the right directory.
    public var right: String { root + "/right" }

    /// Creates a fixture with a new temporary path. It does not write any files.
    ///
    /// - Parameters:
    ///   - count: The number of files on each side.
    ///   - everyNameDiffers: Pass `true` for different names on the two sides.
    public init(count: Int, everyNameDiffers: Bool = false) {
        self.count = count
        self.everyNameDiffers = everyNameDiffers
        self.root = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("files-benchmark-\(UUID().uuidString)")
    }

    /// The relative paths of all left files.
    public var leftPaths: [String] {
        (0..<count).map(Self.leftPath)
    }

    /// Writes all files.
    public func create() throws {
        for index in 0..<count {
            let contents = Data(repeating: UInt8(index % 251), count: 4096)
            try write(contents, to: left + "/" + Self.leftPath(index))
            if everyNameDiffers {
                let path = index.isMultiple(of: 2) ? Self.renamedPath(index) : Self.otherPath(index)
                try write(contents, to: right + "/" + path)
                continue
            }
            switch index % 10 {
                case 8:
                    try write(contents.dropLast() + [255], to: right + "/" + Self.leftPath(index))
                case 9:
                    try write(contents, to: right + "/" + Self.renamedPath(index))
                default:
                    try write(contents, to: right + "/" + Self.leftPath(index))
            }
        }
    }

    /// Deletes all files of the fixture.
    public func remove() {
        try? FileManager.default.removeItem(atPath: root)
    }

    private static func leftPath(_ index: Int) -> String {
        "album \(index / 10)/photo-\(index).jpg"
    }

    /// Returns a path with a similar name, such as `phtoo-49.jpg`.
    ///
    /// Fuzzy matching with a precision of 0.8 finds the pair.
    private static func renamedPath(_ index: Int) -> String {
        "album \(index / 10)/phtoo-\(index).jpg"
    }

    /// Returns a path with a name that is not similar to a left name, such as `scan 49.png`.
    private static func otherPath(_ index: Int) -> String {
        "album \(index / 10)/scan \(index).png"
    }

    private func write(_ data: Data, to path: String) throws {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: path))
    }
}
