import Foundation

/// `count` photos of 4 KB, ten per folder on both sides, all already copied to the right: a
/// second run that finds nothing to do. Each photo has a content of its own, and a date that
/// ten photos share.
///
/// The copies are at the paths that `pattern` gives, or at the paths of the left. The two
/// differ only in that, so the gap between their numbers is what the pattern costs.
public struct PhotoFixture: Sendable {
    public static let pattern = "{year}/{month}-{day}/{file}"

    public let root: String
    public let count: Int
    public let isNamedByTags: Bool

    public var left: String { root + "/left" }
    public var right: String { root + "/right" }

    public init(count: Int, isNamedByTags: Bool) {
        self.count = count
        self.isNamedByTags = isNamedByTags
        self.root = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("files-benchmark-\(UUID().uuidString)")
    }

    public func create() throws {
        let sample = try Data(contentsOf: URL(filePath: MediaFixture.sample(Self.photo)))
        for index in 0..<count {
            // A date for each folder, with the same count of bytes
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
