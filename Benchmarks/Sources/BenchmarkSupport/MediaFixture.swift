import Foundation

/// The files that the tag benchmarks read: samples of the tests, and large files made for them
public enum MediaFixture {
    /// A sample from `Tests/MediaSamples`, such as `tagged/music/FLAC.flac`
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

    /// An MP4 file with 20 MB of pictures before the box that describes it
    public static func largeVideo() throws -> Data {
        let sample = try Data(contentsOf: URL(filePath: sample("tagged/video/MP4.mp4")))
        // The type of the file is a box of 28 bytes or more, with its length at its start
        let type = sample.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        return sample.prefix(type) + big(20_000_008) + Data("mdat".utf8) + Data(count: 20_000_000)
            + sample.dropFirst(type)
    }

    /// The size of a cover in a file with a large one
    private static let cover = Data(repeating: 1, count: 3_000_000)

    /// An MP3 file with ID3v2.4, whose cover comes before the title
    public static func mp3WithCover() -> Data {
        let frames = id3Frame("APIC", cover) + id3Frame("TIT2", Data([3]) + Data("Title".utf8))
        return Data("ID3".utf8) + [4, 0, 0] + synchsafe(frames.count) + frames
            + Data([0xFF, 0xFB, 0x90, 0x64]) + Data(count: 1_000)
    }

    /// A FLAC file whose cover comes before its comments
    public static func flacWithCover() -> Data {
        flac([(6, cover), (4, comments(["TITLE=Title"]))])
    }

    /// A FLAC file with `count` comments of 100 bytes that no tag is read from
    public static func flac(otherComments count: Int) -> Data {
        let others = (0..<count).map { "COMMENT\($0)=" + String(repeating: "x", count: 90) }
        return flac([(4, comments(others + ["TITLE=Title"]))])
    }

    private static func flac(_ blocks: [(type: UInt8, content: Data)]) -> Data {
        blocks.enumerated().reduce(Data("fLaC".utf8)) { file, block in
            let last: UInt8 = block.offset == blocks.count - 1 ? 0x80 : 0
            return file + [last | block.element.type]
                + big(block.element.content.count).dropFirst() + block.element.content
        }
    }

    private static func comments(_ lines: [String]) -> Data {
        lines.reduce(little(0) + little(lines.count)) { block, line in
            block + little(line.utf8.count) + Data(line.utf8)
        }
    }

    private static func id3Frame(_ name: String, _ content: Data) -> Data {
        Data(name.utf8) + synchsafe(content.count) + [0, 0] + content
    }

    private static func big(_ value: Int) -> Data {
        Data([24, 16, 8, 0].map { UInt8(value >> $0 & 0xFF) })
    }

    private static func little(_ value: Int) -> Data {
        Data(big(value).reversed())
    }

    private static func synchsafe(_ value: Int) -> Data {
        Data([21, 14, 7, 0].map { UInt8(value >> $0 & 0x7F) })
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
