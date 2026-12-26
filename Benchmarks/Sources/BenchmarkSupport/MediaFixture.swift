import Foundation

/// The files that the tag benchmarks read: samples of the tests, and large files made for them
public enum MediaFixture {
    /// A sample from `Tests/MediaSamples`, such as `tagged/image/PNG.png`
    public static func sample(_ name: String) -> String {
        URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../Tests/MediaSamples/\(name)")
            .standardizedFileURL.path(percentEncoded: false)
    }

    /// A path in the temporary directory. Creating the file is a benchmark's setup and
    /// removing it its teardown, so the path is chosen when the benchmark is registered.
    public static func temporaryPath(_ name: String) -> String {
        NSTemporaryDirectory() + "files-benchmark-\(UUID().uuidString)-\(name)"
    }

    public static func write(_ bytes: Data, to path: String) throws {
        try bytes.write(to: URL(filePath: path))
    }

    public static func remove(_ path: String) {
        try? FileManager.default.removeItem(atPath: path)
    }

    /// A photo with 20 MB of pixels after its headers
    public static func largePhoto() throws -> Data {
        try Data(contentsOf: URL(filePath: sample("exiftool/image/Canon.jpg")))
            + Data(count: 20_000_000)
    }
}

/// The least that finding the format of a file takes, to compare a reader with: open the file,
/// get its size, read its first 64 bytes and close it. Returns how many bytes it got.
public func readStart(of path: String) -> Int {
    let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
    guard descriptor >= 0 else {
        return -1
    }
    defer { _ = close(descriptor) }
    var info = stat()
    guard fstat(descriptor, &info) == 0 else {
        return -1
    }
    return withUnsafeTemporaryAllocation(byteCount: 64, alignment: 8) { buffer in
        pread(descriptor, buffer.baseAddress, buffer.count, 0)
    }
}
