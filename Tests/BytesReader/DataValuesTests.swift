import Foundation
import Testing

@testable import BytesReader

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
