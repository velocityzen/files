import Foundation

/// A music library in the temporary directory: albums of ten files, in four formats.
///
/// Each file has the tags of a sample, and then zeros up to 64 KB.
public struct MusicFixture: Sendable {
    /// The paths of all files, in the order of the albums.
    public let paths: [String]
    private let root: String

    /// Creates a description of the library. ``create()`` writes the files.
    ///
    /// - Parameter count: The number of files.
    public init(count: Int) {
        let root = MediaFixture.temporaryPath("library")
        self.root = root
        self.paths = (0..<count).map { index in
            let format = (Self.samples[index % Self.samples.count] as NSString).pathExtension
            return "\(root)/artist \(index / 100)/album \(index / 10)/\(index).\(format)"
        }
    }

    /// Writes the files.
    public func create() throws {
        let contents = try Self.samples.map { name in
            let sample = try Data(contentsOf: URL(filePath: MediaFixture.sample(name)))
            return sample + Data(count: max(0, 65_536 - sample.count))
        }
        for (index, path) in paths.enumerated() {
            try FileManager.default.createDirectory(
                atPath: (path as NSString).deletingLastPathComponent,
                withIntermediateDirectories: true)
            try MediaFixture.write(contents[index % contents.count], to: path)
        }
    }

    /// Removes the library.
    public func remove() {
        MediaFixture.remove(root)
    }

    private static let samples = [
        "tagged/music/FLAC.flac", "tagged/music/ID3v23.mp3", "tagged/music/M4A.m4a",
        "tagged/music/Vorbis.ogg",
    ]
}
