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

    @Test("A download that stopped inside its ID3 tag is damaged, and not another format")
    func fileThatEndsInItsTag() throws {
        let file = FileManager.default.temporaryDirectory
            .appending(path: "\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: file) }
        // The tag has a size of 16 KB, and its only frame has the start of a cover
        let header = Data("ID3".utf8) + [3, 0, 0, 0, 1, 0, 0]
        let cover = Data("APIC".utf8) + [0, 0, 63, 0, 0, 0] + Data(repeating: 0xFF, count: 1_000)
        try (header + cover).write(to: file)
        #expect(MusicTags.read(from: file.path(percentEncoded: false)) == .failure(.damaged))
    }
}
