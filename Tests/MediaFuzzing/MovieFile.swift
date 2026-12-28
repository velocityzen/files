// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import HegelTesting

/// One of the many ways to write an MP4 or QuickTime file
package struct MovieFile: Sendable {
    /// Before the sound and pictures, not after them
    package var isMovieFirst = true
    /// Lengths of eight bytes where four are enough
    package var hasLongSizes = false
    /// As MP4 writes the box with the lists. QuickTime puts no version in it.
    package var hasVersion = true
    /// The box with the date and the length, which are zeros in most tests
    package var header = [UInt8](repeating: 0, count: 100)
    /// Sound and pictures
    package var contents: [UInt8] = [1, 2, 3]

    package init() {}

    package static let any: Gen<MovieFile> = Gen { tc in
        var file = MovieFile()
        file.isMovieFirst = try tc.draw(.bool(), named: "is movie first")
        file.hasLongSizes = try tc.draw(.bool(), named: "has long sizes")
        file.hasVersion = try tc.draw(.bool(), named: "has version")
        file.contents = try tc.draw(.bytes(count: 0...30), named: "contents")
        return file
    }

    /// The whole file, with boxes in the one that describes it
    package func bytes(brand: String, _ boxes: [UInt8]) -> [UInt8] {
        let movie = box(
            "moov", box("mvhd", header) + boxes, isLong: hasLongSizes)
        let contents = box("free", [0, 0]) + box("mdat", contents, isLong: hasLongSizes)
        return box("ftyp", Array(brand.utf8) + [0, 0, 0, 0] + Array("isom".utf8))
            + (isMovieFirst ? movie + contents : contents + movie)
    }

    /// The box with a list of items, and boxes before the list
    package func metadata(before: [UInt8] = [], items: [[UInt8]]) -> [UInt8] {
        let handler = box("hdlr", [UInt8](repeating: 0, count: 25))
        let list = box("ilst", items.flatMap(\.self), isLong: hasLongSizes)
        return box("meta", (hasVersion ? [0, 0, 0, 0] : []) + handler + before + list)
    }

    /// The items that iTunes made common, where they are in a movie
    package func userData(items: [[UInt8]], before: [UInt8] = []) -> [UInt8] {
        // QuickTime ends the box with four zeros
        box("udta", before + metadata(items: items) + (hasVersion ? [] : [0, 0, 0, 0]))
    }

    /// The list of QuickTime: names in one box, and items with their numbers in another
    package func keyed(_ values: [(name: String, value: [UInt8])]) -> [UInt8] {
        let names = values.flatMap { box("mdta", Array($0.name.utf8)) }
        return metadata(
            before: box("keys", [0, 0, 0, 0] + big(values.count, 4) + names),
            items: values.enumerated().map {
                Self.item(big($0.offset + 1, 4), $0.element.value)
            })
    }

    /// An item with one value. The type says how to read it, and 1 is text.
    package static func item(_ name: [UInt8], type: Int = 1, _ value: [UInt8]) -> [UInt8] {
        let content = box("data", big(type, 4) + [0, 0, 0, 0] + value)
        return big(content.count + 8, 4) + name + content
    }

    package static func item(_ name: String, type: Int = 1, _ value: [UInt8]) -> [UInt8] {
        item(name.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }, type: type, value)
    }
}

#endif
