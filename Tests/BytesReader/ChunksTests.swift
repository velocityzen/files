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

    /// A PNG file that has only chunks of pixels, all with the same size. The bytes are made when
    /// they are read.
    private func pixels(chunkSize: Int, count: Int) -> ByteSection {
        let header =
            withUnsafeBytes(of: UInt32(chunkSize).bigEndian, Array.init) + Array("IDAT".utf8)
        let step = header.count + chunkSize + 4
        return ByteSection(
            ByteReader(size: count * step, limit: ByteReader.defaultLimit, windowSize: 4_096) {
                buffer, offset in
                buffer.initializeMemory(as: UInt8.self, repeating: 0)
                for chunk in offset / step...(offset + buffer.count) / step {
                    for (index, byte) in header.enumerated() {
                        let place = chunk * step + index - offset
                        if buffer.indices.contains(place) { buffer[place] = byte }
                    }
                }
                return .success(buffer.count)
            })
    }

    @Test("A large file with the chunks of 4 KB that ffmpeg writes is not over the limit")
    func manyChunks() {
        let result = pixels(chunkSize: 4_096, count: 193_000_000 / 4_108).chunk("eXIf", .png)
        #expect(result.map { $0 == nil } == .success(true))
    }

    @Test("A file that is made of very many small chunks reaches the limit")
    func tooManyChunks() {
        #expect(throws: MediaTagsError.readLimitExceeded) {
            try pixels(chunkSize: 0, count: 10_000_000).chunk("eXIf", .png).get()
        }
    }

    @Test("Pieces that are larger together than any file are damage")
    func hugePieces() throws {
        let file = ByteSection(ByteReader(size: .max / 2) { buffer, _ in .success(buffer.count) })
        #expect(try ByteSection.joined([file, file]).get().size == .max - 1)
        #expect(throws: MediaTagsError.damaged) {
            try ByteSection.joined([file, file, file]).get()
        }
    }
}
