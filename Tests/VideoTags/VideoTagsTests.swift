import Foundation
import VideoTags
import Testing

@Suite("Video tags")
struct VideoTagsTests {
    @Test("A missing file and a file of another kind fail, each with its reason")
    func failures() {
        #expect(
            VideoTags.read(from: "/missing/file")
                == .failure(.unreadable("no such file or directory")))
        // This source file is text
        #expect(VideoTags.read(from: #filePath) == .failure(.unsupportedFormat))
    }
}
