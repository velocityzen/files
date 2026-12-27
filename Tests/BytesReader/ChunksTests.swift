import Foundation
import Testing

@testable import BytesReader

@Suite("Chunks")
struct ChunksTests {
    private func section(_ bytes: [UInt8]) -> ByteSection {
        ByteSection(ByteReader(Data(bytes)))
    }

    @Test("A chunk that is longer than the file is damage, unless the wanted one is before it")
    func tooLong() throws {
        let file = section(
            [0, 0, 0, 9] + Array("wide".utf8) + [1] + [0, 0, 0, 99] + Array("mdat".utf8))
        #expect(try file.chunk("wide", .iso).get()?.readAll().get() == Data([1]))
        #expect(throws: MediaTagsError.damaged) { try file.chunk("moov", .iso).get() }
    }

    @Test("The last chunk of a recording that was stopped has the bytes that are there")
    func cutOff() throws {
        let file = section(
            Array("RIFF".utf8) + [0, 0, 0, 0] + Array("WAVEfmt ".utf8) + [1, 0, 0, 0, 7, 0]
                + Array("data".utf8) + [255, 255, 255, 255, 1, 2, 3])
        let chunks = try file.form().flatMap { $0.chunks(.riff) }.get()
        #expect(chunks.map(\.name) == ["fmt ", "data"])
        #expect(try chunks.map { try $0.content.readAll().get() } == [Data([7]), Data([1, 2, 3])])
    }

    @Test("A box shorter than its own header is damage", arguments: 2...7)
    func tooShort(length: UInt8) {
        let file = section([0, 0, 0, length] + Array("moov".utf8))
        #expect(throws: MediaTagsError.damaged) { try file.chunks(.iso).get() }
    }

    @Test("A section gives nothing from outside it")
    func sections() throws {
        let part = try section(Array(0..<10)).section(at: 2, count: 5).get()
        #expect(try part.readAll().get() == Data([2, 3, 4, 5, 6]))
        #expect(try part.read(at: 3, upTo: 100).get() == Data([5, 6]))
        #expect(part.read(at: 3, count: 3) == .failure(.damaged))
        #expect(part.read(at: -1, count: 1) == .failure(.damaged))
        #expect(part.read(at: 6, upTo: 1) == .failure(.damaged))
        #expect(try part.section(from: 5).get().size == 0)
    }
}
