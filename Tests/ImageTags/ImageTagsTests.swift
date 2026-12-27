import Foundation
import ImageTags
import Testing

@Suite("Image tags")
struct ImageTagsTests {
    @Test("A missing file and a file of another kind fail, each with its reason")
    func failures() {
        #expect(
            ImageTags.read(from: "/missing/file")
                == .failure(.unreadable("no such file or directory")))
        // This source file is text
        #expect(ImageTags.read(from: #filePath) == .failure(.unsupportedFormat))
    }
}
