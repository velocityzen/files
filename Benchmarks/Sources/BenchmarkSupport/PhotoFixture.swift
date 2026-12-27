import Foundation

/// Photos that are already copied to the right side, for benchmarks.
///
/// A sync finds nothing to do. Each photo has 4 KB and its own content, and each folder has ten
/// photos with the same date.
///
/// The copies have the paths from ``pattern`` or the same paths as on the left side. The difference
/// between the two benchmarks is the time that the pattern needs.
public struct PhotoFixture: Sendable {
    /// The pattern that gives the paths of the copies.
    public static let pattern = "{year}/{month}-{day}/{file}"

    /// The path of the temporary folder.
    public let root: String
    /// The number of photos on each side.
    public let count: Int
    /// A Boolean value that indicates whether the copies have the paths from ``pattern``.
    public let isNamedByTags: Bool

    /// The path of the left directory.
    public var left: String { root + "/left" }
    /// The path of the right directory.
    public var right: String { root + "/right" }

    /// Creates a fixture with a new temporary path. It does not write any files.
    ///
    /// - Parameters:
    ///   - count: The number of photos on each side.
    ///   - isNamedByTags: Pass `true` to give the copies the paths from ``pattern``.
    public init(count: Int, isNamedByTags: Bool) {
        self.count = count
        self.isNamedByTags = isNamedByTags
        self.root = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("files-benchmark-\(UUID().uuidString)")
    }

    /// Writes all photos.
    public func create() throws {
        let sample = try Data(contentsOf: URL(filePath: MediaFixture.sample(Self.photo)))
        for index in 0..<count {
            // Each folder has its own date. The new date has the same number of bytes.
            let day = Self.twoDigits(index / 10 % 28 + 1)
            let month = Self.twoDigits(index / 280 % 12 + 1)
            var photo = sample
            while let date = photo.range(of: Data("2003:12:04".utf8)) {
                photo.replaceSubrange(date, with: Data("2026:\(month):\(day)".utf8))
            }
            let number = Data("\(index)".utf8)
            photo += Data(count: 4096 - photo.count - number.count) + number

            let name = "photo-\(index).jpg"
            let path = "album \(index / 10)/\(name)"
            try write(photo, to: "\(left)/\(path)")
            try write(
                photo, to: "\(right)/\(isNamedByTags ? "2026/\(month)-\(day)/\(name)" : path)")
        }
    }

    /// Deletes all files of the fixture.
    public func remove() {
        try? FileManager.default.removeItem(atPath: root)
    }

    private static let photo = "exiftool/image/Canon.jpg"

    private static func twoDigits(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }

    private func write(_ data: Data, to path: String) throws {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: path))
    }
}
