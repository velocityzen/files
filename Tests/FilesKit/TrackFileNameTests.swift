import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("Track file names")
struct TrackFileNameTests {
    @Test("File names lose reserved characters, edge dots and excess length")
    func sanitizing() {
        #expect(TrackFileName.sanitized("a/b\\c:d*e?f\"g<h>i|j") == "a_b_c_d_e_f_g_h_i_j")
        #expect(TrackFileName.sanitized("tab\there") == "tab_here")
        #expect(TrackFileName.sanitized("  Ends with dots... ") == "Ends with dots")
        #expect(TrackFileName.sanitized("...") == "_")

        let long = TrackFileName.sanitized(String(repeating: "й", count: 200))
        #expect(long.utf8.count <= 240)
        #expect(long.allSatisfy { $0 == "й" })
    }

    @Test("Numbers are padded to two digits, or more for long sheets")
    func numbering() {
        #expect(TrackFileName.numberWidth([1, 9]) == 2)
        #expect(TrackFileName.numberWidth([1, 120]) == 3)
        #expect(TrackFileName.numberWidth([]) == 2)
        #expect(TrackFileName.stem(number: 7, width: 3, performer: nil, title: "T") == "007 - T")
        #expect(
            TrackFileName.make(
                number: 3, width: 2, performer: "A/B", title: nil, extension: "flac")
                == "03 - A_B - Track 03.flac")
    }

    @Test("Repeated names get a suffix, ignoring case, and never collide with a real name")
    func deduplicating() {
        #expect(
            TrackFileName.deduplicated(["a.wav", "A.wav", "a.wav", "b.wav"]) == [
                "a.wav", "A (2).wav", "a (3).wav", "b.wav",
            ])
        // A title that already reads "a (2)" pushes the duplicate on to "(3)"
        #expect(
            TrackFileName.deduplicated(["a (2).wav", "a.wav", "a.wav"]) == [
                "a (2).wav", "a.wav", "a (3).wav",
            ])
    }
}

// MARK: - Properties

/// Track file names against what `TrackFileName` promises: no characters that file systems
/// reject or that split paths, nothing at the edges that Finder and Windows strip, a bounded
/// length, and no two names in one folder that differ only in case.
@Suite("Track file name properties", .hegel)
struct TrackFileNameProperties {
    /// Titles full of what sanitizing deals with: reserved characters, edge spaces and dots,
    /// controls, format characters, accents that combine with the character before them,
    /// U+0D4E, which joins the character after it, and multi-byte characters for the length
    /// limit
    static let title: Gen<String> = .oneOf(
        .string(of: .characters("a. /\\:*?\"<>|"), count: 0...12),
        .string(
            of: .characters("a. \t\n\u{301}\u{200D}\u{FEFF}\u{0D4E}\u{3000}/:é😀"), count: 0...12),
        .string(count: 0...40),
        Hegel.zip(Gen.string(of: .characters("aé😀 ."), count: 1...4), Gen.int(in: 1...120))
            .map { String(repeating: $0, count: $1) }
    )

    static let maxBytes: Gen<Int> = .oneOf(
        .just(240),
        .element(of: [1, 2, 3, 4, 5, 239, 241]),
        .int(in: 1...300)
    )

    static let reserved: Set<Unicode.Scalar> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]

    /// No scalar of a sanitized name is reserved, a control or a format character, even when
    /// it combines with the character next to it.
    @Test(.hegel(testCases: 2_000))
    func sanitizedNamesHoldNoUnsafeCharacters() throws {
        // A reserved character and an accent are one `Character`, which once kept the ":"
        try property(examples: [
            ["title": ":\u{301}", "maxBytes": 240], ["title": "AC/\u{301}DC", "maxBytes": 240],
        ]) { tc in
            let title = try tc.draw(Self.title, named: "title")
            let maxBytes = try tc.draw(Self.maxBytes, named: "maxBytes")
            let name = TrackFileName.sanitized(title, maxBytes: maxBytes)
            let unsafe = name.unicodeScalars.filter { scalar in
                Self.reserved.contains(scalar)
                    || [.control, .format].contains(scalar.properties.generalCategory)
            }
            #expect(
                unsafe.isEmpty,
                "\(name.debugDescription) holds \(unsafe.map { String($0).debugDescription })")
        }
    }

    /// A sanitized name is never empty, starts and ends with neither whitespace nor a byte order
    /// mark, does not end with a dot, and fits in `maxBytes` of UTF-8. Its edges are its first
    /// and last scalars, which Finder and Windows strip, even when a scalar next to them makes
    /// them part of a larger `Character`.
    @Test(.hegel(testCases: 2_000))
    func sanitizedNamesAreTrimmedAndFit() throws {
        try property(
            examples: [
                // Dots were stripped after whitespace was trimmed, which left "01 - " for a track
                // titled "..."
                ["title": ": .", "maxBytes": 240], ["title": "01 - ...", "maxBytes": 240],
                // U+0D4E and the dot after it are one `Character`, which once kept the dot
                ["title": "\u{0D4E}.", "maxBytes": 240], ["title": "a\u{0D4E} ", "maxBytes": 240],
            ],
            reaching: ["cut to fit"]
        ) { tc in
            let title = try tc.draw(Self.title, named: "title")
            let maxBytes = try tc.draw(Self.maxBytes, named: "maxBytes")
            let name = TrackFileName.sanitized(title, maxBytes: maxBytes)

            #expect(!name.isEmpty)
            #expect(
                name.unicodeScalars.first.map(Self.isBlank) == false,
                "starts with \(name.debugDescription)")
            #expect(
                name.unicodeScalars.last.map(Self.isBlank) == false,
                "ends with \(name.debugDescription)")
            #expect(name.unicodeScalars.last != ".", "ends with \(name.debugDescription)")
            #expect(name.utf8.count <= maxBytes)
            if title.utf8.count > maxBytes {
                try tc.event("cut to fit")
            }
        }
    }

    /// Sanitizing a sanitized name changes nothing.
    @Test(.hegel(testCases: 2_000))
    func sanitizingIsIdempotent() throws {
        try property(examples: [["title": ": .", "maxBytes": 240]]) { tc in
            let title = try tc.draw(Self.title, named: "title")
            let maxBytes = try tc.draw(Self.maxBytes, named: "maxBytes")
            let once = TrackFileName.sanitized(title, maxBytes: maxBytes)
            #expect(TrackFileName.sanitized(once, maxBytes: maxBytes) == once)
        }
    }

    /// A name that is already safe and short enough comes back unchanged, up to a name that
    /// takes exactly `maxBytes`.
    @Test(.hegel(testCases: 1_000))
    func safeNamesPassUnchanged() throws {
        try property(reaching: ["at the limit"]) { tc in
            let title = try tc.draw(
                Gen.oneOf(
                    Gen.string(of: .characters("aZ09 .-_()'é"), count: 1...20),
                    Gen.string(count: 1...20),
                    Hegel.zip(
                        Gen.string(of: .characters("aé😀 ."), count: 1...4), Gen.int(in: 1...120)
                    )
                    .map { "x" + String(repeating: $0, count: $1) + "x" }
                )
                .filter { title in
                    !title.unicodeScalars.contains { scalar in
                        Self.reserved.contains(scalar)
                            || [.control, .format].contains(scalar.properties.generalCategory)
                    }
                        && title.unicodeScalars.first.map(Self.isBlank) == false
                        && title.unicodeScalars.last.map(Self.isBlank) == false
                        && title.unicodeScalars.last != "."
                },
                named: "title")
            let room = try tc.draw(
                .oneOf(.just(0), .element(of: [1, 2, 3]), .int(in: 0...300)), named: "room")
            let maxBytes = title.utf8.count + room
            #expect(TrackFileName.sanitized(title, maxBytes: maxBytes) == title)
            if room == 0 { try tc.event("at the limit") }
        }
    }

    /// Deduplicated names keep their count and order, differ from each other ignoring case,
    /// and each is the name it replaces or that name with a " (n)" suffix before the
    /// extension.
    @Test(.hegel(testCases: 1_000))
    func deduplicatedNamesNeverCollide() throws {
        try property(reaching: ["renamed a repeat"]) { tc in
            let names = try tc.draw(
                .array(
                    of: Hegel.zip(
                        Gen.oneOf(
                            Gen.element(of: ["a", "A", "a (2)", "a (3)", "b"]),
                            Gen.string(of: .characters("aAß "), count: 1...3)
                        ),
                        Gen.element(of: [".flac", ".FLAC", ".wav"])
                    )
                    .map { $0 + $1 },
                    count: 0...8),
                named: "names")
            let unique = TrackFileName.deduplicated(names)

            #expect(unique.count == names.count)
            #expect(Set(unique.map { $0.lowercased() }).count == unique.count)
            for (name, result) in zip(names, unique) where result != name {
                let stem = (name as NSString).deletingPathExtension
                let pathExtension = (name as NSString).pathExtension
                let suffix = result.dropFirst(stem.count).dropLast(pathExtension.count + 1)
                #expect(result.hasPrefix(stem) && result.hasSuffix(".\(pathExtension)"))
                #expect(
                    suffix.wholeMatch(of: /\ \(([2-9]|[1-9][0-9]+)\)/) != nil,
                    "\(result) from \(name)")
                try tc.event("renamed a repeat")
            }
        }
    }

    /// Names that already differ ignoring case are left alone.
    @Test(.hegel(testCases: 1_000))
    func distinctNamesStayAsTheyAre() throws {
        try property { tc in
            let names = try tc.draw(
                .array(of: .string(of: .characters("aAb ().f"), count: 1...6), count: 0...8)
                    .filter { Set($0.map { $0.lowercased() }).count == $0.count },
                named: "names")
            #expect(TrackFileName.deduplicated(names) == names)
        }
    }

    /// A track's name starts with its number padded with zeros to the sheet's width, and ends
    /// with the extension; the width fits the largest number and is at least two.
    @Test(.hegel(testCases: 1_000))
    func namesStartWithThePaddedNumber() throws {
        // A title ending with U+0D4E makes the extension's dot part of its last `Character`
        try property(
            examples: [
                [
                    "numbers": [0], "number": 0, "performer": String?.none,
                    "title": String?.some("\u{0D4E}"),
                ]
            ],
            reaching: ["three digits"]
        ) { tc in
            let numbers = try tc.draw(
                .array(of: .oneOf(.int(in: 0...99), .int(in: 0...10_000)), count: 1...12),
                named: "numbers")
            let width = TrackFileName.numberWidth(numbers)
            #expect(width == max(2, String(numbers.max() ?? 0).count))

            let number = try tc.draw(.element(of: numbers), named: "number")
            let performer = try tc.draw(.optional(Self.title), named: "performer")
            let title = try tc.draw(.optional(Self.title), named: "title")
            let name = TrackFileName.make(
                number: number, width: width, performer: performer, title: title,
                extension: "flac")

            let digits =
                String(repeating: "0", count: width - String(number).count) + String(number)
            // Compared a scalar at a time: a title can end with U+0D4E, which makes the dot
            // after it part of one `Character`
            #expect(name.unicodeScalars.starts(with: digits.unicodeScalars))
            #expect(name.unicodeScalars.reversed().starts(with: ".flac".unicodeScalars.reversed()))
            if width > 2 {
                try tc.event("three digits")
            }
        }
    }

    static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace || scalar == "\u{FEFF}"
    }
}
