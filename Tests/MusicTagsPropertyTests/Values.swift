// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MusicTags

/// A value as a program writes it
struct Value: Sendable {
    enum Field: CaseIterable, Sendable {
        case title, artist, album, albumArtist, track, trackTotal, disc, discTotal, year, genre
        case composer
    }

    var field: Field
    var written: String
    /// What a text with a number or a date means, known before it is written
    var number: Int?
    var total: Int?

    private static let text: Gen<String> = .oneOf(
        .string(of: .characters("aZ7 -é"), count: 0...14),
        .string(of: .characters("日я é"), count: 0...9),
        // Windows programs have these in one byte, where Latin-1 has control characters
        .string(of: .characters("a’… €"), count: 0...9),
        .just(String(repeating: "long ", count: 80)))

    private typealias Meaning = (written: String, number: Int?, total: Int?)

    /// Every format has two bytes or more for a number
    private static let count: Gen<Int> = .oneOf(
        .int(in: 0...12), .int(in: 0...300), .int(in: 0...65_535))

    /// Zeros in front, a total after it, or no number at all. A zero says that there is none.
    private static let number: Gen<Meaning> = .oneOf(
        Gen { tc in
            let number = try tc.draw(count)
            let zeros = String(repeating: "0", count: try tc.draw(.int(in: 0...3)))
            let written = zeros + String(number)
            guard let total = try tc.draw(.optional(count)) else {
                return (written, positive(number), nil)
            }
            let slash = try tc.draw(.element(of: ["/", " / ", "/ 0"]))
            return ("\(written)\(slash)\(total)", positive(number), positive(total))
        },
        noNumber(["/", "", "A1", "-1", "99999999999999999999"]),
        .just((written: "3/", number: 3, total: nil)))

    /// A year of four digits in each of the usual places, or no year at all
    private static let date: Gen<Meaning> = .oneOf(
        Gen { tc in
            let year = try tc.draw(.oneOf(.int(in: 1900...2100), .int(in: 0...9999)))
            let month = try tc.draw(.int(in: 1...12))
            let day = try tc.draw(.int(in: 1...31))
            let form = try tc.draw(
                .element(of: [
                    "%1$04d", "%1$04d-%2$02d", "%1$04d-%2$02d-%3$02d", "%1$04d%2$02d%3$02d",
                    "%3$02d/%2$02d/%1$04d", "%1$04d-%2$02d-%3$02dT01:02:03",
                ]))
            return (String(format: form, year, month, day), positive(year), nil)
        },
        noNumber(["05", "", "08/08/05", "305"]))

    private static func noNumber(_ texts: [String]) -> Gen<Meaning> {
        Gen<String>.element(of: texts).map { (written: $0, number: nil, total: nil) }
    }

    private static func positive(_ number: Int) -> Int? {
        number == 0 ? nil : number
    }

    private static func any(of fields: [Field]) -> Gen<Value> {
        Gen { tc in try value(of: tc.draw(.element(of: fields)), tc) }
    }

    private static func value(of field: Field, _ tc: TestCase) throws -> Value {
        let meaning: Meaning =
            switch field {
                case .track, .trackTotal, .disc, .discTotal: try tc.draw(number)
                case .year: try tc.draw(date)
                default: (written: try tc.draw(text), number: nil, total: nil)
            }
        return Value(
            field: field, written: meaning.written, number: meaning.number, total: meaning.total)
    }

    /// At most one for each field. Not every tag system has a name for the totals.
    static let list = list(of: Field.allCases.filter { ![.trackTotal, .discTotal].contains($0) })
    static let listWithTotals = list(of: Field.allCases)

    private static func list(of fields: [Field]) -> Gen<[Value]> {
        .array(of: any(of: fields), count: 0...fields.count).map { values in
            values.reduce(into: []) { list, value in
                if !list.contains(where: { $0.field == value.field }) { list.append(value) }
            }
        }
    }
}

extension MusicTags {
    /// The tags that the values mean. Each number is the one that was drawn, and is not read
    /// from the text as the library does it.
    init(_ values: [Value]) {
        let value = { (field: Value.Field) in values.first { $0.field == field } }
        let text = { (field: Value.Field) in
            let text = value(field)?.written.trimmingCharacters(in: .whitespaces) ?? ""
            return text.isEmpty ? nil : text
        }
        self.init(
            title: text(.title), artist: text(.artist), album: text(.album),
            albumArtist: text(.albumArtist), track: value(.track)?.number,
            trackTotal: value(.track)?.total ?? value(.trackTotal)?.number,
            disc: value(.disc)?.number,
            discTotal: value(.disc)?.total ?? value(.discTotal)?.number,
            year: value(.year)?.number, genre: text(.genre), composer: text(.composer))
    }
}

extension String {
    /// The text in one byte for each character, or `nil` if a character has none. This is Latin-1,
    /// with the characters that Windows programs add to it.
    var oneByteCharacters: [UInt8]? {
        let added: [Unicode.Scalar: UInt8] = ["€": 0x80, "…": 0x85, "’": 0x92]
        let bytes = unicodeScalars.map { UInt8(exactly: $0.value) ?? added[$0] }
        return bytes.contains(nil) ? nil : bytes.compactMap(\.self)
    }
}

/// Bytes with many of the ones that mean something, such as 255
let anyBytes: Gen<[UInt8]> = .oneOf(
    .bytes(count: 0...40), .array(of: .element(of: [255, 0, 224, 73]), count: 0...12))

#endif
