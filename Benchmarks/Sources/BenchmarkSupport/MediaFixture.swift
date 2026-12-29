import Foundation

/// Media files for benchmarks: the samples of the tests, and larger files that this type makes.
public enum MediaFixture {
    /// Returns the path of a sample in `Tests/MediaSamples`, such as `tagged/music/FLAC.flac`.
    public static func sample(_ name: String) -> String {
        URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../Tests/MediaSamples/\(name)")
            .standardizedFileURL.path(percentEncoded: false)
    }

    /// Returns a new path in the temporary directory.
    ///
    /// Write the file in the setup of a benchmark and remove it in its teardown.
    public static func temporaryPath(_ name: String) -> String {
        NSTemporaryDirectory() + "files-benchmark-\(UUID().uuidString)-\(name)"
    }

    /// Writes bytes to a file, and creates its folder if necessary.
    public static func write(_ bytes: Data, to path: String) throws {
        let file = URL(filePath: path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file)
    }

    /// Deletes a file.
    public static func remove(_ path: String) {
        try? FileManager.default.removeItem(atPath: path)
    }

    /// Makes a photo with 20 MB of pixels after its headers.
    public static func largePhoto() throws -> Data {
        try Data(contentsOf: URL(filePath: sample("exiftool/image/Canon.jpg")))
            + Data(count: 20_000_000)
    }

    /// Makes an MP4 file with 20 MB of pictures before its tags.
    public static func largeVideo() throws -> Data {
        let sample = try Data(contentsOf: URL(filePath: sample("tagged/video/MP4.mp4")))
        // The first box contains the type of the file, and starts with its own length
        let type = sample.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        return sample.prefix(type) + big(20_000_008) + Data("mdat".utf8) + Data(count: 20_000_000)
            + sample.dropFirst(type)
    }

    /// The bytes of a large cover.
    private static let cover = Data(repeating: 1, count: 3_000_000)

    /// Makes an MP3 file with ID3v2.4 tags and a cover before the title.
    public static func mp3WithCover() -> Data {
        let frames = id3Frame("APIC", cover) + id3Frame("TIT2", Data([3]) + Data("Title".utf8))
        return Data("ID3".utf8) + [4, 0, 0] + synchsafe(frames.count) + frames
            + Data([0xFF, 0xFB, 0x90, 0x64]) + Data(count: 1_000)
    }

    /// Makes a FLAC file with a cover before the comments.
    public static func flacWithCover() -> Data {
        flac([(6, cover), (4, comments(["TITLE=Title"]))])
    }

    /// Makes a FLAC file with a title after `count` other comments of 100 bytes.
    public static func flac(otherComments count: Int) -> Data {
        let others = (0..<count).map { "COMMENT\($0)=" + String(repeating: "x", count: 90) }
        return flac([(4, comments(others + ["TITLE=Title"]))])
    }

    /// Makes a FLAC file from its metadata blocks.
    private static func flac(_ blocks: [(type: UInt8, content: Data)]) -> Data {
        blocks.enumerated().reduce(Data("fLaC".utf8)) { file, block in
            let last: UInt8 = block.offset == blocks.count - 1 ? 0x80 : 0
            return file + [last | block.element.type]
                + big(block.element.content.count).dropFirst() + block.element.content
        }
    }

    /// Makes a block of Vorbis comments.
    static func comments(_ lines: [String]) -> Data {
        lines.reduce(little(0) + little(lines.count)) { block, line in
            block + little(line.utf8.count) + Data(line.utf8)
        }
    }

    /// Makes an ID3v2.4 frame.
    static func id3Frame(_ name: String, _ content: Data) -> Data {
        Data(name.utf8) + synchsafe(content.count) + [0, 0] + content
    }

    /// Returns a number as four big-endian bytes.
    static func big(_ value: Int) -> Data {
        Data([24, 16, 8, 0].map { UInt8(value >> $0 & 0xFF) })
    }

    /// Returns a number as four little-endian bytes.
    static func little(_ value: Int) -> Data {
        Data(big(value).reversed())
    }

    /// Returns a number as four bytes of 7 bits, as ID3v2 tags store it.
    static func synchsafe(_ value: Int) -> Data {
        Data([21, 14, 7, 0].map { UInt8(value >> $0 & 0x7F) })
    }
}

/// Does the minimum of work that is necessary to find the format of a file.
///
/// This opens the file, gets its size, reads the first 64 bytes, and closes the file. Compare the
/// time of a reader with the time of this function.
///
/// - Returns: The number of bytes that were read, or -1 if the file cannot be opened.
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
