import Foundation
import HegelTesting
import Testing

@testable import MediaBytes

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

@Suite("Chunks properties", .hegel)
struct ChunksProperties {
    struct Part: Sendable {
        var name: String
        var content: [UInt8]
        /// For a box, its length in the longer form
        var isLong: Bool
    }

    static let parts: Gen<[Part]> = .array(
        of: Hegel.zip(
            .element(of: ["moov", "©nam", "id3 ", "a\0b\u{FF}"]), .bytes(count: 0...9), .bool()
        ).map { Part(name: $0, content: $1, isLong: $2) }, count: 0...6)

    static func number(_ value: Int, _ width: Int, _ order: ByteOrder) -> [UInt8] {
        let bytes = (0..<width).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        return order == .little ? bytes : bytes.reversed()
    }

    static func write(_ part: Part, _ layout: ChunkLayout, isLast: Bool, isOpen: Bool) -> [UInt8] {
        let name = part.name.unicodeScalars.map { UInt8($0.value) }
        let count = part.content.count
        return switch layout {
            case .iso where isLast && isOpen: [0, 0, 0, 0] + name + part.content
            case .iso where part.isLong:
                [0, 0, 0, 1] + name + number(count + 16, 8, .big) + part.content
            case .iso: number(count + 8, 4, .big) + name + part.content
            case .png: number(count, 4, .big) + name + part.content + [1, 2, 3, 4]
            case .riff, .iff:
                name + number(count, 4, layout == .riff ? .little : .big) + part.content
                    // The last chunk can lack its filling
                    + (count % 2 == 1 && !(isLast && isOpen) ? [0] : [])
        }
    }

    /// Chunks written one after another in any layout read back with their names and contents,
    /// after any start and before up to seven bytes of filling. A search ends at the first
    /// with the name.
    @Test(.hegel(testCases: 2_000))
    func chunksReadBack() throws {
        try property(
            reaching: ["long box", "open end", "odd length", "filling", "found", "not found"]
        ) { tc in
            let layout = try tc.draw(
                .element(of: [ChunkLayout.iso, .riff, .iff, .png]), named: "layout")
            let parts = try tc.draw(Self.parts, named: "parts")
            let start = try tc.draw(.int(in: 0...5), named: "start")
            let isOpen = try tc.draw(.bool(), named: "is open")
            let filling = isOpen ? 0 : try tc.draw(.int(in: 0...7), named: "filling")

            let written = parts.enumerated().flatMap { index, part in
                Self.write(part, layout, isLast: index == parts.count - 1, isOpen: isOpen)
            }
            let bytes =
                [UInt8](repeating: 5, count: start) + written + Array(repeating: 0, count: filling)
            let file = ByteSection(ByteReader(Data(bytes)))

            let chunks = try file.chunks(layout, from: start).get()
            #expect(chunks.map(\.name) == parts.map(\.name))
            #expect(
                try chunks.map { try Array($0.content.readAll().get()) } == parts.map(\.content))

            let wanted = try tc.draw(.element(of: ["moov", "©nam", "none"]), named: "wanted")
            let found = try file.chunk(wanted, layout, from: start).get()
            #expect(
                try found.map { try Array($0.readAll().get()) }
                    == parts.first { $0.name == wanted }?.content)

            try tc.event(found == nil ? "not found" : "found")
            if filling > 0 { try tc.event("filling") }
            if layout == .iso, parts.dropLast().contains(where: \.isLong) {
                try tc.event("long box")
            }
            if layout == .iso, isOpen, !parts.isEmpty { try tc.event("open end") }
            if layout == .riff, parts.dropLast().contains(where: { $0.content.count % 2 == 1 }) {
                try tc.event("odd length")
            }
        }
    }
}
