import FP
import Foundation

/// One value of a list in a movie box
package struct MovieValue: Sendable, Equatable {
    /// Ways to read the bytes
    private enum Kind: Equatable {
        /// As the number says that QuickTime gives to each way
        case type(UInt32)
        /// Text of an old list, in an encoding that no program is careful with
        case oldText
    }

    package let name: String
    private let kind: Kind
    package let bytes: Data

    /// The first value of an item, or nil if it has none. The type and the language, four bytes
    /// each, come before the value.
    static func read(_ item: Chunk, named name: String) -> Result<MovieValue?, MediaTagsError> {
        item.content.chunk("data", .iso)
            .mapFound { $0.readAll() }
            .map { data in
                data.flatMap { $0.integer(UInt32.self, at: 0, .big) }.map { type in
                    MovieValue(name: name, kind: .type(type), bytes: data?.dropFirst(8) ?? Data())
                }
            }
    }

    /// The first text of an entry in the oldest list. Its length and its language, two bytes
    /// each, come before it.
    static func readText(_ entry: Chunk) -> Result<MovieValue?, MediaTagsError> {
        entry.content.readAll().map { bytes in
            bytes.integer(UInt16.self, at: 0, .big).map { length in
                MovieValue(
                    name: entry.name, kind: .oldText,
                    bytes: bytes.dropFirst(4).prefix(Int(length)))
            }
        }
    }

    package var text: String? {
        switch kind {
            case .type(2): bytes.text(.utf16(.big))
            case .type: bytes.text(.utf8)
            case .oldText: bytes.text(.utf8) ?? bytes.text(.macRoman)
        }
    }

    /// A whole number of one to eight bytes
    package var number: Int? {
        guard (1...8).contains(bytes.count) else {
            return nil
        }
        return Int(exactly: bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }
}
