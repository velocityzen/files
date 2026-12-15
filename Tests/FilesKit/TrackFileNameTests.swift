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
    /// and multi-byte characters for the length limit
    static let title: Gen<String> = .oneOf(
        .string(of: .characters("a. /\\:*?\"<>|"), count: 0...12),
        .string(of: .characters("a. \t\n\u{301}\u{200D}\u{FEFF}/:é😀"), count: 0...12),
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
        try property(examples: [["title": ":\u{301}", "maxBytes": 240], ["title": "AC/\u{301}DC", "maxBytes": 240]]) { tc in
            let title = try tc.draw(Self.title, named: "title")
            let maxBytes = try tc.draw(Self.maxBytes, named: "maxBytes")
            let name = TrackFileName.sanitized(title, maxBytes: maxBytes)
            let unsafe = name.unicodeScalars.filter { scalar in
                Self.reserved.contains(scalar)
                    || [.control, .format].contains(scalar.properties.generalCategory)
            }
            #expect(unsafe.isEmpty, "\(name.debugDescription) holds \(unsafe.map { String($0).debugDescription })")
        }
    }

    /// A sanitized name is never empty, starts and ends with neither whitespace nor a byte order
    /// mark, does not end with a dot, and fits in `maxBytes` of UTF-8.
    @Test(.hegel(testCases: 2_000))
    func sanitizedNamesAreTrimmedAndFit() throws {
        // Dots were stripped after whitespace was trimmed, which left "01 - " for a track
        // titled "..."
        try property(
            examples: [["title": ": .", "maxBytes": 240], ["title": "01 - ...", "maxBytes": 240]],
            reaching: ["cut to fit"]
        ) { tc in
            let title = try tc.draw(Self.title, named: "title")
            let maxBytes = try tc.draw(Self.maxBytes, named: "maxBytes")
            let name = TrackFileName.sanitized(title, maxBytes: maxBytes)

            #expect(!name.isEmpty)
            #expect(name.first.map(Self.isBlank) == false, "starts with \(name.debugDescription)")
            #expect(name.last.map(Self.isBlank) == false, "ends with \(name.debugDescription)")
            #expect(name.last != ".")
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

    /// A name that is already safe and short enough comes back unchanged.
    @Test(.hegel(testCases: 1_000))
    func safeNamesPassUnchanged() throws {
        try property { tc in
            let title = try tc.draw(
                Gen.oneOf(
                    Gen.string(of: .characters("aZ09 .-_()'é"), count: 1...20),
                    Gen.string(count: 1...20)
                )
                .filter { title in
                    !title.unicodeScalars.contains { scalar in
                        Self.reserved.contains(scalar)
                            || [.control, .format].contains(scalar.properties.generalCategory)
                    }
                        && title.first.map(Self.isBlank) == false
                        && title.last.map(Self.isBlank) == false && title.last != "."
                },
                named: "title")
            #expect(TrackFileName.sanitized(title) == title)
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
                #expect(suffix.wholeMatch(of: /\ \(([2-9]|[1-9][0-9]+)\)/) != nil, "\(result) from \(name)")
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
        try property(reaching: ["three digits"]) { tc in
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

            let digits = String(repeating: "0", count: width - String(number).count) + String(number)
            #expect(name.hasPrefix(digits))
            #expect(name.hasSuffix(".flac"))
            if width > 2 {
                try tc.event("three digits")
            }
        }
    }

    static func isBlank(_ character: Character) -> Bool {
        character.isWhitespace || character == "\u{FEFF}"
    }
}
