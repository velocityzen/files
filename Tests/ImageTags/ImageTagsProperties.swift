import Foundation
import HegelTesting
import MediaBytes
import MediaSamples
import Testing

@testable import ImageTags

@Suite("Image tags properties", .hegel)
struct ImageTagsProperties {
    static func read(_ bytes: [UInt8]) -> Result<ImageTags, MediaTagsError> {
        readTags(from: ByteReader(Data(bytes)), in: ImageTags.formats)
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
                "jpeg", "png", "webP", "heif",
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
                expected.make = value(make)
            }
            if let model = try tc.draw(.optional(Self.text), named: "model") {
                try add(0x0110, model, to: &image)
                expected.camera = value(model)
            }
            if let lens = try tc.draw(.optional(Self.text), named: "lens") {
                try add(0xA434, lens, to: &details)
                expected.lens = value(lens)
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
                }
            }
            if let digitized { try add(0x9004, digitized.text, to: &details) }
            expected.captured = original?.date ?? digitized?.date

            let block = EXIFBlock(
                isBigEndian: try tc.draw(.bool(), named: "is big-endian"), image: image,
                details: details.isEmpty ? nil : details,
                areDetailsFirst: try tc.draw(.bool(), named: "are details first"),
                others: try tc.draw(
                    .array(of: .bytes(count: 10...10), count: 0...2), named: "others"))
            let hasBlock = try tc.draw(.bool(probability: 0.9), named: "has block")
            let file = try ImageBuilder.file(format, hasBlock ? block.bytes : nil, tc)
            #expect(Self.read(file) == .success(hasBlock ? expected : ImageTags()))

            try tc.event("\(format)")
            guard hasBlock else {
                try tc.event("no block")
                return
            }
            if expected.make != nil, expected.camera != nil, expected.lens != nil,
                expected.captured != nil
            {
                try tc.event("all tags")
            }
            try tc.event(
                original?.date != nil
                    ? "original date" : digitized?.date != nil ? "digitized date" : "no date")
        }
    }

    static let damage: Gen<Damage> = Gen { tc in
        let position = try tc.draw(.oneOf(.int(in: 0...300), .int(in: 0...10_000)))
        switch try tc.draw(.int(in: 0...3)) {
            case 0:
                return .overwrite(
                    at: position,
                    with: try tc.draw(
                        .oneOf(
                            .bytes(count: 1...4),
                            .element(of: [
                                [0, 0, 0, 0], [0, 0, 0, 1], [1, 0, 0, 0], [0, 0, 0, 8],
                                [8, 0, 0, 0], [255, 255, 255, 255], [127, 255, 255, 255],
                                [255, 255, 255, 127],
                            ]))))
            case 1: return .insert(try tc.draw(.bytes(count: 1...9)), at: position)
            case 2: return .remove(at: position, count: try tc.draw(.int(in: 1...20)))
            default: return .cut(at: position)
        }
    }

    static let samples = Result {
        try MediaSamples.Origin.allCases.flatMap { origin in
            try MediaSamples.names(.image, origin).map { name in
                try Data(contentsOf: URL(filePath: MediaSamples.path(name, .image, origin)))
            }
        }
    }

    /// A sample with any damage gives tags or a reason, never a crash, and never costs more
    /// than a few reads for each of its bytes.
    @Test(.hegel(testCases: 3_000))
    func damagedSamplesEnd() throws {
        let samples = try Self.samples.get()
        try property(reaching: ["tags", "no tags", "damaged", "wrong kind"]) { tc in
            let sample = try tc.draw(.int(in: 0...(samples.count - 1)), named: "sample")
            let damage = try tc.draw(.array(of: Self.damage, count: 1...4), named: "damage")
            let file = damage.reduce(samples[sample]) { $1.apply(to: $0) }

            let reader = ByteReader(file, limit: 512 * (file.count + 1_000) * 4)
            switch readTags(from: reader, in: ImageTags.formats) {
                case .success(let tags): try tc.event(tags == ImageTags() ? "no tags" : "tags")
                case .failure(.damaged): try tc.event("damaged")
                case .failure(.wrongKind): try tc.event("wrong kind")
                case .failure(let error): Issue.record("\(error)")
            }
        }
    }
}
