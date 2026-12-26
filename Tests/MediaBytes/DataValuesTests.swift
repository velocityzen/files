import Foundation
import HegelTesting
import Testing

@testable import MediaBytes

@Suite("Values in bytes")
struct DataValuesTests {
    @Test("Integers read in both byte orders")
    func integers() {
        let data = Data([0x00, 0x2A, 0x01, 0x02, 0x03, 0x04])
        #expect(data.integer(UInt16.self, at: 0, .big) == 42)
        #expect(data.integer(UInt16.self, at: 0, .little) == 0x2A00)
        #expect(data.integer(UInt32.self, at: 2, .big) == 0x0102_0304)
        #expect(data.integer(UInt32.self, at: 3, .big) == nil)
    }

    @Test("Text ends at the first NUL and loses the spaces around it")
    func text() {
        #expect(Data("Canon\0\u{1}\u{2}".utf8).text(.utf8) == "Canon")
        #expect(Data("NIKON D70      \0".utf8).text(.utf8) == "NIKON D70")
        #expect(Data([0xE9, 0x74, 0xE9]).text(.latin1) == "été")
        #expect(Data([0x00, 0x41, 0x00, 0x00, 0xD8]).text(.utf16(.big)) == "A")
    }

    @Test("Text that is empty or not valid in its encoding is no text")
    func noText() {
        #expect(Data().text(.utf8) == nil)
        #expect(Data("  \n\0Canon".utf8).text(.utf8) == nil)
        #expect(Data([0x41, 0xFF]).text(.utf8) == nil)
        // One byte left over, and half of a surrogate pair
        #expect(Data([0x41, 0x00, 0x42]).text(.utf16(.little)) == nil)
        #expect(Data([0xD8, 0x3D]).text(.utf16(.big)) == nil)
    }
}

// MARK: - Properties

/// Values in bytes against references that work on plain arrays, a byte at a time
@Suite("Values in bytes properties", .hegel)
struct DataValuesProperties {
    /// The bytes as a slice whose indices start at `skipped`
    static func slice(_ bytes: [UInt8], skipping skipped: Int) -> Data {
        (Data(count: skipped) + Data(bytes)).dropFirst(skipped)
    }

    static func offsets(size: Int) -> Gen<Int> {
        .oneOf(
            .int(in: 0...size),
            .element(of: [size - 1, size - 2, size - 4, size - 8, size + 1, -1, .max, .min]),
            .int())
    }

    /// The bytes at an offset added up by their place values, or nil when some are missing
    static func reference(_ bytes: [UInt8], at offset: Int, width: Int, _ order: ByteOrder)
        -> UInt64?
    {
        let places = (0..<width).map { offset.addingReportingOverflow($0) }
        guard places.allSatisfy({ !$0.overflow && bytes.indices.contains($0.partialValue) }) else {
            return nil
        }
        let ordered = places.map { bytes[$0.partialValue] }
        return (order == .big ? ordered : ordered.reversed())
            .reduce(0) { $0 * 256 + UInt64($1) }
    }

    /// An integer of any width, at any offset and in either byte order, is the sum of its
    /// bytes by their place values. It is nil exactly when a byte is missing.
    @Test(.hegel(testCases: 2_000))
    func integersAreTheirBytes() throws {
        try property(reaching: ["whole", "some bytes missing", "at the end", "in a slice"]) { tc in
            let bytes = try tc.draw(.bytes(count: 0...20), named: "bytes")
            let skipped = try tc.draw(.int(in: 0...3), named: "skipped")
            let offset = try tc.draw(Self.offsets(size: bytes.count), named: "offset")
            let width = try tc.draw(.element(of: [1, 2, 4, 8]), named: "width")
            let order = try tc.draw(.element(of: [ByteOrder.big, .little]), named: "order")

            let data = Self.slice(bytes, skipping: skipped)
            let value: UInt64? =
                switch width {
                    case 1: data.integer(UInt8.self, at: offset, order).map(UInt64.init)
                    case 2: data.integer(UInt16.self, at: offset, order).map(UInt64.init)
                    case 4: data.integer(UInt32.self, at: offset, order).map(UInt64.init)
                    default: data.integer(UInt64.self, at: offset, order)
                }
            #expect(value == Self.reference(bytes, at: offset, width: width, order))

            if value == nil {
                if bytes.indices.contains(offset) { try tc.event("some bytes missing") }
            } else {
                try tc.event("whole")
                if offset + width == bytes.count { try tc.event("at the end") }
                if skipped > 0 { try tc.event("in a slice") }
            }
        }
    }

    static let encodings: Gen<TextEncoding> = .element(of: [
        .utf8, .latin1, .utf16(.big), .utf16(.little),
    ])

    static func encode(_ text: String, _ encoding: TextEncoding) -> [UInt8] {
        switch encoding {
            case .utf8: Array(text.utf8)
            case .latin1: text.unicodeScalars.map { UInt8($0.value) }
            case .utf16(let order):
                text.utf16.flatMap { unit in
                    let bytes = [UInt8(unit >> 8), UInt8(unit & 0xFF)]
                    return order == .big ? bytes : bytes.reversed()
                }
        }
    }

    /// Text written in any encoding reads back without the spaces around it, whatever bytes
    /// follow its NUL. In UTF-16, `Ā` (01 00) and `A` (00 41) put two zero bytes side by side
    /// that are not a NUL.
    @Test(.hegel(testCases: 2_000))
    func textReadsBack() throws {
        try property(reaching: ["ends at a NUL", "ends at the end", "zeros of two characters"]) {
            tc in
            let encoding = try tc.draw(Self.encodings, named: "encoding")
            // Latin-1 holds only the first two. None is a space, so what is read back is the
            // whole word.
            let alphabet = encoding == .latin1 ? "Aé" : "AéĀ日😀"
            let word = try tc.draw(
                .string(of: .characters(alphabet), count: 1...12), named: "word")
            let before = try tc.draw(.string(of: .characters(" \n"), count: 0...3), named: "before")
            let after = try tc.draw(.string(of: .characters(" \n"), count: 0...3), named: "after")
            let garbage = try tc.draw(.optional(.bytes(count: 0...9)), named: "garbage")
            let skipped = try tc.draw(.int(in: 0...3), named: "skipped")

            let text = Self.encode(before + word + after, encoding)
            let end = garbage.map { Self.encode("\0", encoding) + $0 } ?? []
            #expect(Self.slice(text + end, skipping: skipped).text(encoding) == word)

            try tc.event(garbage == nil ? "ends at the end" : "ends at a NUL")
            if zip(text, text.dropFirst()).contains(where: { $0 == 0 && $1 == 0 }) {
                try tc.event("zeros of two characters")
            }
        }
    }

    /// Any bytes give either no text, or text that is not empty, holds no NUL and has no space
    /// at its ends. In UTF-8 it is the text Foundation reads from the bytes before the NUL.
    @Test(.hegel(testCases: 2_000))
    func anyBytesGiveCleanTextOrNone() throws {
        try property(reaching: ["text", "no text"]) { tc in
            let encoding = try tc.draw(Self.encodings, named: "encoding")
            let byte = Gen<UInt8>.oneOf(
                .element(of: [0x41, 0x20, 0x00, 0xC3, 0xA9, 0xD8, 0xDC, 0xFF]),
                .integer(in: 0...255))
            let bytes = try tc.draw(.array(of: byte, count: 0...24), named: "bytes")
            let text = Data(bytes).text(encoding)

            if let text {
                #expect(!text.isEmpty)
                #expect(!text.unicodeScalars.contains("\0"))
                #expect(text.unicodeScalars.first?.properties.isWhitespace == false)
                #expect(text.unicodeScalars.last?.properties.isWhitespace == false)
            }
            if encoding == .utf8 {
                let reference = String(data: Data(bytes.prefix { $0 != 0 }), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                #expect((text ?? "") == (reference ?? ""))
            }
            try tc.event(text == nil ? "no text" : "text")
        }
    }
}
