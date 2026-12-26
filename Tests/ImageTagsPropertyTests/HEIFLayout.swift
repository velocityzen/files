// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MediaFuzzing

/// One of the many ways to write where the items of a HEIF file are
struct HEIFLayout: Sendable {
    var locationVersion: Int
    var offsetWidth: Int
    var lengthWidth: Int
    var baseWidth: Int
    var indexWidth: Int
    var hasWideNumbers: Bool
    /// In the `idat` box, not in `mdat`
    var isInMetadata: Bool
    var areLocationsFirst: Bool
    /// Where to cut the EXIF item in two, or in one piece
    var split: Int?
    /// How many bytes the item says to skip before the block
    var skipped: Int

    static func generate(_ tc: TestCase) throws -> HEIFLayout {
        let version = try tc.draw(.int(in: 0...2), named: "location version")
        let base = try tc.draw(.element(of: [0, 4, 8]), named: "base width")
        return HEIFLayout(
            locationVersion: version,
            offsetWidth: try tc.draw(.element(of: [4, 8]), named: "offset width"),
            lengthWidth: try tc.draw(.element(of: [4, 8]), named: "length width"),
            baseWidth: base,
            indexWidth: version == 0
                ? 0 : try tc.draw(.element(of: [0, 4, 8]), named: "index width"),
            hasWideNumbers: try tc.draw(.bool(), named: "has wide numbers"),
            isInMetadata: version > 0 ? try tc.draw(.bool(), named: "is in metadata") : false,
            areLocationsFirst: try tc.draw(.bool(), named: "are locations first"),
            split: try tc.draw(.optional(.int(in: 1...30)), named: "split"),
            skipped: try tc.draw(.int(in: 0...7), named: "skipped"))
    }

    private static func box(_ name: String, _ content: [UInt8]) -> [UInt8] {
        big(content.count + 8, 4) + Array(name.utf8) + content
    }

    func file(items: [[UInt8]], exif: [UInt8]?) -> [UInt8] {
        let exifItem = exif.map { big(skipped, 4) + [UInt8](repeating: 7, count: skipped) + $0 }
        let all = items.map { ("hvc1", $0) } + (exifItem.map { [("Exif", $0)] } ?? [])
        let data = all.flatMap(\.1)
        let type = Self.box("ftyp", Array("heic".utf8) + [0, 0, 0, 0] + Array("mif1".utf8))

        // The size of `meta` doesn't depend on the offsets in it, so they can come from a draft
        let draft = metadata(all, dataStart: 0, data: data)
        let dataStart = isInMetadata ? 0 : type.count + draft.count + 8
        return type + metadata(all, dataStart: dataStart, data: data)
            + Self.box("mdat", isInMetadata ? [] : data)
    }

    private func metadata(_ items: [(String, [UInt8])], dataStart: Int, data: [UInt8]) -> [UInt8] {
        var locations: [UInt8] =
            [UInt8(locationVersion), 0, 0, 0]
            + [UInt8(offsetWidth << 4 | lengthWidth), UInt8(baseWidth << 4 | indexWidth)]
            + big(items.count, locationVersion < 2 ? 2 : 4)
        var names: [UInt8] =
            [hasWideNumbers ? 1 : 0, 0, 0, 0] + big(items.count, hasWideNumbers ? 4 : 2)
        var offset = dataStart
        for (index, (type, content)) in items.enumerated() {
            let number = index + 1
            let base = baseWidth == 0 ? 0 : offset / 2
            let first = split.map { min($0, content.count) } ?? content.count
            let pieces =
                split == nil || type != "Exif"
                ? [(offset, content.count)]
                : [(offset, first), (offset + first, content.count - first)]
            locations += big(number, locationVersion < 2 ? 2 : 4)
            if locationVersion > 0 { locations += big(isInMetadata ? 1 : 0, 2) }
            locations += big(0, 2) + big(base, baseWidth) + big(pieces.count, 2)
            for (start, length) in pieces {
                locations +=
                    big(1, indexWidth) + big(start - base, offsetWidth) + big(length, lengthWidth)
            }
            names += Self.box(
                "infe",
                [hasWideNumbers ? 3 : 2, 0, 0, 0] + big(number, hasWideNumbers ? 4 : 2) + [0, 0]
                    + Array(type.utf8) + [0])
            offset += content.count
        }
        let lists = [Self.box("iinf", names), Self.box("iloc", locations)]
        return Self.box(
            "meta",
            [0, 0, 0, 0] + Self.box("hdlr", [UInt8](repeating: 0, count: 25))
                + (areLocationsFirst ? lists.reversed() : lists).flatMap(\.self)
                + (isInMetadata ? Self.box("idat", data) : []))
    }
}

#endif
