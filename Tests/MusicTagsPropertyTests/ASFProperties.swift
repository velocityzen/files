// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import HegelTesting
import MediaFuzzing
import Testing

@testable import MusicTags

/// A WMA file: a header with objects, and sound after it
struct ASFFile: Sendable {
    struct NamedValue: Sendable {
        var name: String
        var type = 0
        var value: [UInt8]

        var bytes: [UInt8] {
            let name = ASFFile.text(name)
            return little(name.count, 2) + name + little(type, 2) + little(value.count, 2) + value
        }
    }

    var title: String
    var artist: String
    var values: [NamedValue]
    var isDescriptionFirst = true
    /// The content of an object that has no wanted values
    var other: [UInt8] = [1, 2, 3]

    /// With the zero at the end that the format asks for
    static func text(_ text: String) -> [UInt8] {
        text.utf16.flatMap { little(Int($0), 2) } + [0, 0]
    }

    private static func object(_ identifier: String, _ content: [UInt8]) -> [UInt8] {
        let bytes = identifier.split(separator: " ").compactMap { UInt8($0, radix: 16) }
        return bytes + little(content.count + 24, 8) + content
    }

    var bytes: [UInt8] {
        let title = Self.text(title)
        let artist = Self.text(artist)
        let description = Self.object(
            "33 26 B2 75 8E 66 CF 11 A6 D9 00 AA 00 62 CE 6C",
            [title, artist, [65, 0], [], []].flatMap { little($0.count, 2) } + title + artist
                + [65, 0])
        let named = Self.object(
            "40 A4 D0 D2 07 E3 D2 11 97 F0 00 A0 C9 5E A8 50",
            little(values.count, 2) + values.flatMap(\.bytes))
        let other = Self.object("01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 0F 10", other)
        let objects =
            isDescriptionFirst ? [description, other, named] : [named, other, description]
        return Self.object(
            "30 26 B2 75 8E 66 CF 11 A6 D9 00 AA 00 62 CE 6C",
            little(objects.count, 4) + [1, 2] + objects.flatMap(\.self)) + [1, 2, 3]
    }
}

@Suite("ASF properties", .hegel)
struct ASFProperties {
    private static let names: [Value.Field: String] = [
        .album: "WM/AlbumTitle", .albumArtist: "WM/AlbumArtist", .track: "WM/TrackNumber",
        .disc: "WM/PartOfSet", .year: "WM/Year", .genre: "WM/Genre", .composer: "WM/Composer",
    ]

    /// A number as a text, or as an integer of two, four or eight bytes
    private static func value(_ value: Value, _ tc: TestCase) throws -> ASFFile.NamedValue? {
        guard let name = names[value.field] else {
            return nil
        }
        let widths = [3: 4, 4: 8, 5: 2]
        let type = try tc.draw(.element(of: [0, 3, 4, 5]), named: "type")
        // Text can be digits too
        let isNumber = [.track, .disc, .year].contains(value.field)
        // An integer has no zeros in front, so the year 0305 is no integer of four digits
        guard isNumber, let number = Int(value.written), let width = widths[type],
            number >= 0, number >> (width * 8 - 1) == 0,
            value.field != .year || String(number) == value.written
        else {
            return ASFFile.NamedValue(name: name, value: ASFFile.text(value.written))
        }
        try tc.event("integer")
        return ASFFile.NamedValue(name: name, type: type, value: little(number, width))
    }

    /// The values of both objects of the header read back.
    @Test(.hegel(testCases: 1_500))
    func valuesReadBack() throws {
        try property(reaching: ["integer", "picture"]) { tc in
            let values = try tc.draw(Value.list, named: "values")
            let written = { (field: Value.Field) in
                values.first { $0.field == field }?.written ?? ""
            }
            let picture = try tc.draw(.optional(anyBytes), named: "picture")
            let named = try values.compactMap { try Self.value($0, tc) }
            let file = ASFFile(
                title: written(.title), artist: written(.artist),
                values: (picture.map { [.init(name: "WM/Picture", type: 1, value: $0)] } ?? [])
                    // A name of a value with a type that holds no text
                    + [.init(name: "WM/Genre", type: 2, value: [1, 0, 0, 0])] + named,
                isDescriptionFirst: try tc.draw(.bool(), named: "is description first"))
            #expect(MusicTags.read(file.bytes) == .success(MusicTags(values)))
            if picture != nil { try tc.event("picture") }
        }
    }
}

#endif
