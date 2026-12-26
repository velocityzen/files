import Foundation

@testable import FilesKit

/// A small JPEG file with an EXIF block, to test what tags do to paths
struct Photo: Sendable, Equatable {
    /// As the camera writes it: `2026:12:26 01:02:03`
    var date: String?
    var make: String?
    /// What the photo shows, so two photos with the same tags can differ
    var pixels: String = ""

    var data: Data {
        let number = { (value: Int, width: Int) in
            (0..<width).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        let texts = [(0x010F, make), (0x9003, date)].compactMap { tag, text in
            text.map { (tag, Array($0.utf8) + [0, 0, 0, 0]) }
        }
        var directory = number(texts.count, 2)
        var heap: [UInt8] = []
        let heapStart = 8 + 2 + 12 * texts.count + 4
        for (tag, bytes) in texts {
            directory += number(tag, 2) + number(2, 2) + number(bytes.count, 4)
            directory += number(heapStart + heap.count, 4)
            heap += bytes
        }
        let block = [0x4D, 0x4D, 0, 42] + number(8, 4) + directory + number(0, 4) + heap
        let segment = Array("Exif\0\0".utf8) + block
        return Data(
            [0xFF, 0xD8, 0xFF, 0xE1] + number(segment.count + 2, 2) + segment
                + [0xFF, 0xDA] + Array(pixels.utf8))
    }

    /// A JPEG file whose EXIF block ends too early
    static let damaged = Data([0xFF, 0xD8, 0xFF, 0xE1, 0, 12] + Array("Exif\0\0MM\0*".utf8))
}

extension TestHelpers {
    /// Creates a temporary directory with files of any content
    static func createTestDirectory(data files: [String: Data]) throws -> URL {
        let directory = try createTestDirectory(files: [:])
        for (path, content) in files {
            let file = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: file)
        }
        return directory
    }

    /// Every file below a directory, with its content
    static func contents(of directory: URL) throws -> [String: Data] {
        let paths = try FileManager.default.subpathsOfDirectory(
            atPath: directory.path(percentEncoded: false))
        return try paths.reduce(into: [:]) { result, path in
            let file = directory.appendingPathComponent(path)
            if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                result[path] = try Data(contentsOf: file)
            }
        }
    }
}
