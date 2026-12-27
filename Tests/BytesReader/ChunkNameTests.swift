import Foundation
import Testing

@testable import BytesReader

@Suite("Chunk names")
struct ChunkNameTests {
    @Test("A literal, a text and the bytes of a file give the same name")
    func sameName() {
        #expect(ChunkName("moov") == "moov")
        #expect(Data("..moov".utf8).name(at: 2) == "moov")
        #expect(ChunkName(code: 0x6D6F_6F76) == "moov")
    }

    @Test("Each byte is one Latin-1 character")
    func latin1() {
        let name = Data([0xA9, 0x6E, 0x61, 0x6D]).name(at: 0)
        #expect(name == "©nam")
        #expect(name == ChunkName("©nam"))
        #expect(name?.text == "©nam")
        #expect(ChunkName(code: 1).text == "\0\0\0\u{1}")
    }

    @Test(
        "A text that is not four Latin-1 characters is no name",
        arguments: ["", "moo", "moovs", "日nam"])
    func noName(text: String) {
        #expect(ChunkName(text) == nil)
    }

    @Test("There is no name if fewer than four bytes are left")
    func tooShort() {
        #expect(Data("moov".utf8).name(at: 1) == nil)
        #expect(Data("moov".utf8).name(at: -1) == nil)
        #expect(Data().name(at: .max) == nil)
    }
}
