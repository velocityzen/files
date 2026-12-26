// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MusicTags

/// A value as a program writes it
struct Value: Sendable {
    enum Field: CaseIterable, Sendable {
        case title, artist, album, albumArtist, track, disc, year, genre, composer
    }

    var field: Field
    var written: String

    private static let text: Gen<String> = .oneOf(
        .string(of: .characters("aZ7 -é"), count: 0...14),
        .string(of: .characters("日я é"), count: 0...9),
        .just(String(repeating: "long ", count: 80)))

    private static let number: Gen<String> = .element(of: [
        "3", "03", "3/12", "12/0", "0", "0/0", "", "A1", "255",
    ])

    private static let date: Gen<String> = .element(of: [
        "2005", "2005-08-08", "20050808", "08/08/2005", "2005-08-08T01:02:03", "0000", "05", "",
    ])

    private static let any: Gen<Value> = Gen { tc in
        let field = try tc.draw(.element(of: Field.allCases))
        let written =
            switch field {
                case .track, .disc: try tc.draw(number)
                case .year: try tc.draw(date)
                default: try tc.draw(text)
            }
        return Value(field: field, written: written)
    }

    /// At most one for each field
    static let list: Gen<[Value]> = .array(of: any, count: 0...9).map { values in
        values.reduce(into: []) { list, value in
            if !list.contains(where: { $0.field == value.field }) { list.append(value) }
        }
    }
}

extension MusicTags {
    /// The tags that the values mean, looked up in a table and not worked out as the library
    /// does it
    init(_ values: [Value]) {
        let written = { (field: Value.Field) in
            values.first { $0.field == field }?.written.trimmingCharacters(in: .whitespaces) ?? ""
        }
        let text = { (field: Value.Field) in written(field).isEmpty ? nil : written(field) }
        let numbers = ["3": 3, "03": 3, "3/12": 3, "12/0": 12, "255": 255]
        self.init(
            title: text(.title), artist: text(.artist), album: text(.album),
            albumArtist: text(.albumArtist), track: numbers[written(.track)],
            disc: numbers[written(.disc)], year: written(.year).contains("2005") ? 2005 : nil,
            genre: text(.genre), composer: text(.composer))
    }
}

/// Bytes with many of the ones that mean something, such as 255
let anyBytes: Gen<[UInt8]> = .oneOf(
    .bytes(count: 0...40), .array(of: .element(of: [255, 0, 224, 73]), count: 0...12))

#endif
