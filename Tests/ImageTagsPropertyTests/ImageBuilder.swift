// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MediaFuzzing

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
    /// Bytes between the header and the first directory, which then comes before everything else.
    /// Without them the values come first.
    var afterHeader: [UInt8]?
    /// Entries with other tags, whose offsets point anywhere
    var others: [[UInt8]]

    private func number(_ value: Int, _ width: Int) -> [UInt8] {
        isBigEndian ? big(value, width) : little(value, width)
    }

    var bytes: [UInt8] {
        let imageSize = 2 + 12 * (others.count + image.count + (details == nil ? 0 : 1)) + 4
        let detailsSize = details.map { 2 + 12 * $0.count + 4 } ?? 0
        let directoriesStart = 8 + (afterHeader?.count ?? 0)
        let heapStart = afterHeader == nil ? 8 : directoriesStart + imageSize + detailsSize
        var heap: [UInt8] = []
        let entry = { (text: Text) -> [UInt8] in
            let head = number(text.tag, 2) + number(2, 2) + number(text.bytes.count, 4)
            guard text.bytes.count > 4 else {
                return head + text.bytes + [UInt8](repeating: 0, count: 4 - text.bytes.count)
            }
            heap += [UInt8](repeating: 0xEE, count: text.gap)
            defer { heap += text.bytes }
            return head + number(heapStart + heap.count, 4)
        }
        var imageEntries = others.map { number(0xC000, 2) + $0 } + image.map(entry)
        let detailEntries = details.map { $0.map(entry) }

        let start = afterHeader == nil ? 8 + heap.count : directoriesStart
        let areDetailsFirst = areDetailsFirst && afterHeader == nil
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
        let header =
            (isBigEndian ? [0x4D, 0x4D, 0, 42] : [0x49, 0x49, 42, 0]) + number(imageStart, 4)
        let directories = areDetailsFirst ? detailBytes + imageBytes : imageBytes + detailBytes
        return afterHeader.map { header + $0 + directories + heap } ?? header + heap + directories
    }
}

/// An image with an EXIF block somewhere in it, or with none
enum ImageBuilder {
    /// A TIFF file with an empty directory
    private static let noBlock: [UInt8] = [0x49, 0x49, 42, 0, 8, 0, 0, 0, 0, 0]

    /// What cameras write between the header and the first directory of a file of their own
    private static func afterHeader(_ format: Format) -> [UInt8]? {
        switch format {
            case .orf: []
            case .rw2:
                [
                    0x88, 0xE7, 0x74, 0xD8, 0xF8, 0x25, 0x1D, 0x4D, 0x94, 0x7A, 0x6E, 0x77, 0x82,
                    0x2B, 0x5D, 0x6A,
                ]
            default: nil
        }
    }

    /// The first four bytes of a file that is a TIFF structure
    private static func signature(_ format: Format, _ exif: EXIFBlock?) -> [UInt8] {
        switch (format, exif?.isBigEndian ?? false) {
            case (.orf, false): Array("IIRO".utf8)
            case (.orf, true): Array("MMOR".utf8)
            // Panasonic has no big-endian files
            case (.rw2, false): [0x49, 0x49, 0x55, 0]
            case (_, false): [0x49, 0x49, 42, 0]
            case (_, true): [0x4D, 0x4D, 0, 42]
        }
    }

    private static func jpeg(
        _ block: [UInt8]?, before: [[UInt8]], _ tc: TestCase
    ) throws -> [UInt8] {
        let segment = { (marker: UInt8, content: [UInt8]) -> [UInt8] in
            [0xFF, marker] + big(content.count + 2, 2) + content
        }
        let filling = try tc.draw(.int(in: 0...2), named: "filling")
        return [0xFF, 0xD8] + before.flatMap { segment(0xE1, $0) }
            + [UInt8](repeating: 0xFF, count: filling)
            + (block.map { segment(0xE1, label + $0) } ?? []) + segment(0xDA, [1, 2])
    }

    /// Canon writes the directory with the details as a structure of its own
    private static func cr3(
        _ exif: EXIFBlock?, before: [[UInt8]], _ tc: TestCase
    ) throws -> [UInt8] {
        let canon: [UInt8] = [
            0x85, 0xC0, 0xB6, 0x87, 0x82, 0x0F, 0x11, 0xE0, 0x81, 0x11, 0xF4, 0xCE, 0x46, 0x2B,
            0x6A, 0x48,
        ]
        let isLong = try tc.draw(.bool(), named: "is long")
        var parts = before.flatMap { box("CNCV", $0) }
        if let exif {
            let part = { (texts: [EXIFBlock.Text]) -> [UInt8] in
                var block = exif
                block.image = texts
                block.details = nil
                return block.bytes
            }
            parts += box("CMT1", part(exif.image), isLong: isLong)
            parts += exif.details.map { box("CMT2", part($0)) } ?? []
        }
        // A box with a number of someone else comes first
        let others = before.flatMap { box("uuid", $0 + box("CMT1", noBlock)) }
        let hasMovie = try tc.draw(.bool(), named: "has movie") || exif != nil
        return box("ftyp", Array("crx ".utf8) + [0, 0, 0, 1] + Array("isom".utf8))
            + (hasMovie ? box("moov", others + box("uuid", canon + parts)) : [])
            + box("mdat", [1, 2, 3])
    }

    enum Format: CaseIterable, Sendable {
        case tiff, jpeg, png, webP, heif, orf, rw2, raf, cr3
    }

    static let label: [UInt8] = Array("Exif\0\0".utf8)

    /// Parts of the format's own kind to put before the block, with any content
    static func file(_ format: Format, _ exif: EXIFBlock?, _ tc: TestCase) throws -> [UInt8] {
        let block = exif?.bytes
        let before = try tc.draw(.array(of: .bytes(count: 0...9), count: 0...3), named: "before")
        let isLabeled = try tc.draw(.bool(), named: "is labeled")
        let labeled = block.map { isLabeled ? label + $0 : $0 }
        switch format {
            case .tiff:
                return signature(format, exif) + (block ?? noBlock).dropFirst(4)
            case .orf, .rw2:
                var exif =
                    exif
                    ?? EXIFBlock(
                        isBigEndian: false, image: [], areDetailsFirst: false, others: [])
                exif.afterHeader = afterHeader(format)
                return signature(format, exif) + exif.bytes.dropFirst(4)
            case .jpeg:
                return try jpeg(block, before: before, tc)
            case .raf:
                let filling = try tc.draw(.bytes(count: 0...20), named: "before the photo")
                return Array("FUJIFILMCCD-RAW ".utf8) + [UInt8](repeating: 48, count: 68)
                    + big(88 + filling.count, 4) + filling + (try jpeg(block, before: before, tc))
            case .cr3:
                return try cr3(exif, before: before, tc)
            case .png:
                let chunk = { (name: String, content: [UInt8]) in
                    big(content.count, 4) + Array(name.utf8) + content + [9, 9, 9, 9]
                }
                return [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
                    + chunk("IHDR", big(1, 4) + big(1, 4) + [8, 2, 0, 0, 0])
                    + (before + [[]]).flatMap { chunk("IDAT", $0) }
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

#endif
