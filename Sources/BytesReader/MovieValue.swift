import FP
import Foundation

/// One value that describes an MP4 or QuickTime file.
package struct MovieValue: Sendable, Equatable {
    /// The way in which the bytes store the value.
    private enum Kind: Equatable {
        /// A type number that QuickTime defines. For example, 1 is UTF-8 and 2 is UTF-16.
        case type(UInt32)
        /// A text from the user data. The file does not reliably say which encoding it has.
        case oldText
    }

    /// The short or long name of the value, such as `©nam`.
    package let name: String
    private let kind: Kind
    /// The bytes of the value, without its type and its language.
    package let bytes: Data

    /// Reads the first value of an item in a metadata list.
    ///
    /// The type and the language come before the value. Each has four bytes.
    ///
    /// - Parameters:
    ///   - item: The box of the item.
    ///   - name: The name to give to the value.
    /// - Returns: The value, or `nil` if the item has none.
    static func read(_ item: Chunk, named name: String) -> Result<MovieValue?, MediaTagsError> {
        item.content.chunk("data", .iso)
            .mapFound { $0.readAll() }
            .map { data in
                data.flatMap { $0.integer(UInt32.self, at: 0, .big) }.map { type in
                    MovieValue(name: name, kind: .type(type), bytes: data?.dropFirst(8) ?? Data())
                }
            }
    }

    /// Reads the first text of an entry in the user data.
    ///
    /// The length and the language of the text come before it. Each has two bytes.
    ///
    /// - Returns: The text, or `nil` if the entry is too short to have one.
    static func readText(_ entry: Chunk) -> Result<MovieValue?, MediaTagsError> {
        entry.content.readAll().map { bytes in
            bytes.integer(UInt16.self, at: 0, .big).map { length in
                MovieValue(
                    name: entry.name.text, kind: .oldText,
                    bytes: bytes.dropFirst(4).prefix(Int(length)))
            }
        }
    }

    /// The value as text, or `nil` if it is empty or not valid text.
    package var text: String? {
        switch kind {
            case .type(2): bytes.text(.utf16(.big))
            case .type: bytes.text(.utf8)
            case .oldText: bytes.text(.utf8) ?? bytes.text(.macRoman)
        }
    }
}
