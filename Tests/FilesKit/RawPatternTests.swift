import Foundation
import MediaSamples
import Testing

@testable import FilesKit
@testable import files

@Suite("Patterns for raw images")
struct RawPatternTests {
    /// A raw file of Fujifilm, and the JPEG image that it holds, which the camera also writes
    /// as a file of its own
    private static let pair = Result {
        let raw = try Data(contentsOf: URL(filePath: MediaSamples.path("FujiFilm.raf", .raw)))
        return ["DCIM/DSCF1.RAF": raw, "DCIM/DSCF1.JPG": Data(raw.dropFirst(148).prefix(12_167))]
    }

    @Test("A raw file and the JPEG of the same photo go to the same folder")
    func pairs() async throws {
        try await Sides.with(left: Self.pair.get(), right: [:]) { sides in
            let pattern = "{year}-{month}-{day}/{lens|camera}/{file}"
            let result = try TestHelpers.runFiles(
                ["cp", sides.leftPath, sides.rightPath, "--image-path", pattern], in: sides.left)
            #expect(result.status == 0)
            #expect(
                try Set(TestHelpers.contents(of: sides.right).keys) == [
                    "2007-05-22/FinePix S5Pro/DSCF1.RAF", "2007-05-22/FinePix S5Pro/DSCF1.JPG",
                ])
        }
    }
}
