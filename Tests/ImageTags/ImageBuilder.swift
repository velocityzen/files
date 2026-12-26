import Foundation
import HegelTesting

/// Bytes of numbers, most significant first
func big(_ value: Int, _ width: Int) -> [UInt8] {
    (0..<width).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
}

func little(_ value: Int, _ width: Int) -> [UInt8] {
    big(value, width).reversed()
}

/// An EXIF block with chosen text at chosen tags, laid out in any of the ways the format allows
struct EXIFBlock: Sendable {
    struct Text: Sendable {
        var tag: Int
        var bytes: [UInt8]
        /// Bytes between the value before and this one
        var gap: Int
    }

    var isBigEndian: Bool
    /// The values of the first directory, and those of the one it points to
    var image: [Text]
    var details: [Text]?
    var areDetailsFirst: Bool
    /// Entries with other tags, whose offsets point anywhere
    var others: [[UInt8]]

    private func number(_ value: Int, _ width: Int) -> [UInt8] {
        isBigEndian ? big(value, width) : little(value, width)
    }

    var bytes: [UInt8] {
        var heap: [UInt8] = []
        let entry = { (text: Text) -> [UInt8] in
            let head = number(text.tag, 2) + number(2, 2) + number(text.bytes.count, 4)
            guard text.bytes.count > 4 else {
                return head + text.bytes + [UInt8](repeating: 0, count: 4 - text.bytes.count)
            }
            heap += [UInt8](repeating: 0xEE, count: text.gap)
            defer { heap += text.bytes }
            return head + number(8 + heap.count, 4)
        }
        var imageEntries = others.map { number(0xC000, 2) + $0 } + image.map(entry)
        let detailEntries = details.map { $0.map(entry) }

        let imageSize = 2 + 12 * (imageEntries.count + (details == nil ? 0 : 1)) + 4
        let detailsSize = detailEntries.map { 2 + 12 * $0.count + 4 } ?? 0
        let start = 8 + heap.count
        let imageStart = areDetailsFirst ? start + detailsSize : start
        let detailsStart = areDetailsFirst ? start : start + imageSize
        if details != nil {
            imageEntries.append(
                number(0x8769, 2) + number(4, 2) + number(1, 4) + number(detailsStart, 4))
        }
        let directory = { (entries: [[UInt8]]) in
            // No directory follows
            number(entries.count, 2) + entries.flatMap(\.self) + number(0, 4)
        }
        let imageBytes = directory(imageEntries)
        let detailBytes = detailEntries.map(directory) ?? []
        return (isBigEndian ? [0x4D, 0x4D, 0, 42] : [0x49, 0x49, 42, 0]) + number(imageStart, 4)
            + heap + (areDetailsFirst ? detailBytes + imageBytes : imageBytes + detailBytes)
    }
}

/// An image with an EXIF block somewhere in it, or with none
enum ImageBuilder {
    enum Format: CaseIterable, Sendable {
        case tiff, jpeg, png, webP, heif
    }

    static let label: [UInt8] = Array("Exif\0\0".utf8)

    /// Parts of the format's own kind to put before the block, with any content
    static func file(_ format: Format, _ block: [UInt8]?, _ tc: TestCase) throws -> [UInt8] {
        let before = try tc.draw(.array(of: .bytes(count: 0...9), count: 0...3), named: "before")
        let isLabeled = try tc.draw(.bool(), named: "is labeled")
        let labeled = block.map { isLabeled ? label + $0 : $0 }
        switch format {
            case .tiff:
                return block ?? [0x49, 0x49, 42, 0, 8, 0, 0, 0, 0, 0]
            case .jpeg:
                let segment = { (marker: UInt8, content: [UInt8]) in
                    [0xFF, marker] + big(content.count + 2, 2) + content
                }
                let filling = try tc.draw(.int(in: 0...2), named: "filling")
                return [0xFF, 0xD8] + before.flatMap { segment(0xE1, $0) }
                    + [UInt8](repeating: 0xFF, count: filling)
                    + (block.map { segment(0xE1, label + $0) } ?? []) + segment(0xDA, [1, 2])
            case .png:
                let chunk = { (name: String, content: [UInt8]) in
                    big(content.count, 4) + Array(name.utf8) + content + [9, 9, 9, 9]
                }
                return [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
                    + before.flatMap { chunk("IDAT", $0) }
                    + (labeled.map { chunk("eXIf", $0) } ?? []) + chunk("IEND", [])
            case .webP:
                let chunk = { (name: String, content: [UInt8]) in
                    Array(name.utf8) + little(content.count, 4) + content
                        + [UInt8](repeating: 0, count: content.count % 2)
                }
                return chunk(
                    "RIFF",
                    Array("WEBP".utf8) + before.flatMap { chunk("VP8 ", $0) }
                        + (labeled.map { chunk("EXIF", $0) } ?? []))
            case .heif:
                return try HEIFLayout.generate(tc).file(items: before, exif: labeled)
        }
    }
}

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
