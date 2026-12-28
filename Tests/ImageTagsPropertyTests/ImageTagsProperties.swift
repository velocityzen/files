// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Bytes
import BytesReader
import Foundation
import HegelTesting
import MediaFuzzing
import MediaSamples
import Testing

@testable import ImageTags

@Suite("Image tags properties", .hegel)
struct ImageTagsProperties {
    static func read(_ bytes: [UInt8]) -> Result<ImageTags, MediaTagsError> {
        readTags(in: Data(bytes), formats: ImageTags.formats)
    }

    /// Words with spaces around them, short enough to fit in an entry or too long for one
    static let text: Gen<String> = .string(of: .characters("aZ7 -é日"), count: 0...14)

    /// What a camera writes for a date, and the date that it means, if any
    static let date: Gen<(text: String, date: CaptureDate?)> = Gen { tc in
        let parts = try [
            tc.draw(.element(of: [0, 1, 1999, 2026, 9999])), tc.draw(.int(in: 0...13)),
            tc.draw(.int(in: 0...32)), tc.draw(.int(in: 0...24)), tc.draw(.int(in: 0...60)),
            tc.draw(.int(in: 0...61)),
        ]
        let suffix = try tc.draw(.element(of: ["", " ", ".25+01:00"]))
        let separator = try tc.draw(.element(of: [":", "/", "-"]))
        let written = String(
            format: "%04d\(separator)%02d\(separator)%02d %02d:%02d:%02d", parts[0], parts[1],
            parts[2], parts[3], parts[4], parts[5])
        return (
            written + suffix,
            CaptureDate(
                year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4],
                second: parts[5])
        )
    }

    /// Tags written into an image of any format, in any layout, read back as they were. A date
    /// that no calendar has gives way to the next one, and an image with no block has no tags.
    @Test(.hegel(testCases: 3_000))
    func tagsReadBack() throws {
        try property(
            reaching: [
                "no block", "all tags", "original date", "digitized date", "no date", "tiff",
                "jpeg", "png", "webP", "heif", "orf", "rw2", "raf", "cr3", "dashes for a lens",
            ]
        ) { tc in
            let format = try tc.draw(
                .element(of: ImageBuilder.Format.allCases), named: "format")
            var expected = ImageTags()
            var image: [EXIFBlock.Text] = []
            var details: [EXIFBlock.Text] = []

            func add(_ tag: Int, _ text: String, to directory: inout [EXIFBlock.Text]) throws {
                let isTerminated = try tc.draw(.bool(), named: "is terminated")
                directory.append(
                    .init(
                        tag: tag, bytes: Array(text.utf8) + (isTerminated ? [0] : []),
                        gap: try tc.draw(.int(in: 0...3), named: "gap")))
            }
            func value(_ text: String) -> String? {
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                return trimmed.isEmpty ? nil : trimmed
            }
            if let make = try tc.draw(.optional(Self.text), named: "make") {
                try add(0x010F, make, to: &image)
                expected.cameraMake = value(make)
            }
            if let model = try tc.draw(.optional(Self.text), named: "model") {
                try add(0x0110, model, to: &image)
                expected.cameraModel = value(model)
            }
            let anyLens = Gen<String>.oneOf(Self.text, .element(of: ["----", "-"]))
            if let lens = try tc.draw(.optional(anyLens), named: "lens") {
                try add(0xA434, lens, to: &details)
                expected.lens = value(lens).flatMap { Set($0) == ["-"] ? nil : $0 }
                if lens == "----" { try tc.event("dashes for a lens") }
            }
            // The date of the last change, which is never the answer
            try add(0x0132, "1970:01:01 00:00:00", to: &image)
            let original = try tc.draw(.optional(Self.date), named: "original")
            let digitized = try tc.draw(.optional(Self.date), named: "digitized")
            if let original {
                if try tc.draw(.bool(), named: "is original in the image") {
                    try add(0x9003, original.text, to: &image)
                } else {
                    try add(0x9003, original.text, to: &details)
                    // The one with the details counts if both directories have a date
                    if original.date != nil, try tc.draw(.bool(), named: "has a second date") {
                        try add(0x9003, "1971:01:01 00:00:00", to: &image)
                    }
                }
            }
            if let digitized { try add(0x9004, digitized.text, to: &details) }
            expected.captureDate = original?.date ?? digitized?.date

            let block = EXIFBlock(
                isBigEndian: format == .rw2
                    ? false : try tc.draw(.bool(), named: "is big-endian"), image: image,
                details: details.isEmpty ? nil : details,
                areDetailsFirst: try tc.draw(.bool(), named: "are details first"),
                others: try tc.draw(
                    .array(of: .bytes(count: 10...10), count: 0...2), named: "others"))
            let hasBlock = try tc.draw(.bool(probability: 0.9), named: "has block")
            let file = try ImageBuilder.file(format, hasBlock ? block : nil, tc)
            #expect(Self.read(file) == .success(hasBlock ? expected : ImageTags()))

            try tc.event("\(format)")
            guard hasBlock else {
                try tc.event("no block")
                return
            }
            if expected.cameraMake != nil, expected.cameraModel != nil, expected.lens != nil,
                expected.captureDate != nil
            {
                try tc.event("all tags")
            }
            try tc.event(
                original?.date != nil
                    ? "original date" : digitized?.date != nil ? "digitized date" : "no date")
        }
    }

    static let samples = Result {
        try MediaSamples.contents(.image) + MediaSamples.contents(.raw)
    }

    /// Samples with any damage give tags or a reason, and never a crash.
    @Test(.hegel(testCases: 3_000))
    func damagedSamplesEnd() throws {
        let samples = try Self.samples.get()
        try property(reaching: Fuzzing.outcomes) { tc in
            try Fuzzing.read(samples, in: ImageTags.formats, empty: ImageTags(), tc)
        }
    }

    /// A file can be very large without taking space on the disk, and it can name all its bytes
    /// as a piece of the EXIF block again and again.
    @Test func hugeItem() {
        let size = 1 << 47
        let entry = box("infe", [2, 0, 0, 0] + big(1, 2) + big(0, 2) + Array("Exif".utf8))
        let pieces = [[UInt8]](repeating: big(0, 8) + big(size, 8), count: 65_535)
        let locations =
            [0, 0, 0, 0, 0x88, 0] + big(1, 2) + big(1, 2) + big(0, 2) + big(pieces.count, 2)
        let metadata =
            box("iinf", [0, 0, 0, 0] + big(1, 2) + entry)
            + box("iloc", locations + pieces.flatMap(\.self))
        let start =
            box("ftyp", Array("heic".utf8) + [0, 0, 0, 0] + Array("mif1".utf8))
            + box("meta", [0, 0, 0, 0] + metadata)
        let reader = ByteReader(size: size, limit: ByteReader.defaultLimit) { bytes, offset in
            for byte in start.dropFirst(offset).prefix(bytes.freeCapacity) { bytes.append(byte) }
            bytes.append(repeating: 0, count: bytes.freeCapacity)
            return .success(())
        }
        #expect(readTags(from: reader, type: .heic, in: ImageTags.formats) == .failure(.damaged))
    }
}

#endif
