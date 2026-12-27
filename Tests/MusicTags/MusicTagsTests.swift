import Foundation
import MusicTags
import Testing

@Suite("Music tags")
struct MusicTagsTests {
    @Test("A missing file and a file of another kind fail, each with its reason")
    func failures() {
        #expect(
            MusicTags.read(from: "/missing/file")
                == .failure(.unreadable("no such file or directory")))
        // This source file is text
        #expect(MusicTags.read(from: #filePath) == .failure(.unsupportedFormat))
    }
}
