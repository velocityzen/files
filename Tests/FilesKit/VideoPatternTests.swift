import Foundation
import MediaSamples
import Testing

@testable import FilesKit
@testable import files

@Suite("Patterns for videos")
struct VideoPatternTests {
    private static let samples = Result {
        try [("Keys.mov", "IMG_1.MOV"), ("UserData.mov", "b.mov"), ("MP4.mp4", "c.mp4")]
            .reduce(into: [String: Data]()) { files, names in
                let path = MediaSamples.path(names.0, .video, .tagged)
                files["DCIM/\(names.1)"] = try Data(contentsOf: URL(filePath: path))
            }
    }

    private static func copy(_ arguments: [String], config: String = "") async throws -> Set<String>
    {
        let right = [".files": Data(config.utf8)]
        return try await Sides.with(left: samples.get(), right: right) { sides in
            let result = try TestHelpers.runFiles(
                ["cp", sides.leftPath, sides.rightPath] + arguments, in: sides.left)
            #expect(result.status == 0)
            return try Set(TestHelpers.contents(of: sides.right).keys).subtracting([".files"])
        }
    }

    @Test("Videos go to the folders of their date, by a flag or by a key")
    func dates() async throws {
        let pattern = "{year}/{month}-{day}/{file}"
        let expected: Set = ["2025/06-07/IMG_1.MOV", "2026/12-26/b.mov", "2026/12-26/c.mp4"]
        #expect(try await Self.copy(["--video-path", pattern]) == expected)
        #expect(try await Self.copy([], config: "videoPath = \(pattern)\n") == expected)
    }

    @Test("An episode is named by its show, and a video of a camera by its maker")
    func shows() async throws {
        let pattern = "{show|make}/{season|\"-\"}x{episode|\"-\"} {title} {file}"
        #expect(
            try await Self.copy(["--video-path", pattern]) == [
                "The Show/02x07 Título 日本 c.mp4", "Maker/-x- Título 日本 IMG_1.MOV",
                "Maker/-x- Título 日本 b.mov",
            ])
    }
}
