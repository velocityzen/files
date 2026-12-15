import FP
import Foundation

/// Safe, unique file names for cut tracks
enum TrackFileName {
    /// Leaves room for an extension and a " (2)" suffix within the 255-byte name limit
    private static let maxStemBytes = 240
    private static let reserved: Set<Unicode.Scalar> = [
        "/", "\\", ":", "*", "?", "\"", "<", ">", "|",
    ]

    /// Digits to pad track numbers to: two, or more for a sheet with 100 tracks or more
    static func numberWidth(_ numbers: [Int]) -> Int {
        max(2, String(numbers.max() ?? 0).count)
    }

    /// "NN - Title.ext", or "NN - Performer - Title.ext" when the track has its own performer;
    /// "NN - Track NN.ext" for a title that is missing, or holds only whitespace and dots
    static func make(
        number: Int, width: Int, performer: String?, title: String?, extension pathExtension: String
    ) -> String {
        let stem = stem(number: number, width: width, performer: performer, title: title)
        return "\(sanitized(stem)).\(pathExtension)"
    }

    static func stem(number: Int, width: Int, performer: String?, title: String?) -> String {
        let paddedNumber =
            String(repeating: "0", count: max(0, width - String(number).count)) + String(number)
        return [
            paddedNumber, performer.flatMap(nonBlank),
            title.flatMap(usableTitle) ?? "Track \(paddedNumber)",
        ]
        .compact()
        .joined(separator: " - ")
    }

    /// The text, or nil when it holds nothing but whitespace
    private static func nonBlank(_ text: String) -> String? {
        text.unicodeScalars.allSatisfy(\.isBlank) ? nil : text
    }

    /// The title, or nil when it holds nothing but whitespace and dots: `sanitized` strips
    /// those at the end of a name, so such a title would leave "NN -"
    private static func usableTitle(_ text: String) -> String? {
        text.unicodeScalars.allSatisfy { $0.isBlank || $0 == "." } ? nil : text
    }

    /// Adds " (2)", " (3)", … to names that repeat, ignoring case, so no track replaces another
    static func deduplicated(_ names: [String]) -> [String] {
        names.reduce(into: (names: [String](), used: Set<String>())) { result, name in
            let unique = uniqueName(name, avoiding: result.used)
            result.names.append(unique)
            result.used.insert(unique.lowercased())
        }
        .names
    }

    /// The name itself when it is free, so the numbered names are only built for a repeat
    private static func uniqueName(_ name: String, avoiding used: Set<String>) -> String {
        guard used.contains(name.lowercased()) else {
            return name
        }
        let stem = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        // At most used.count numbered names can be taken, so the search always ends
        return (2...).lazy.map { "\(stem) (\($0)).\(pathExtension)" }
            .first { !used.contains($0.lowercased()) } ?? name
    }

    /// Replaces characters that file systems reject or that split paths, then trims what
    /// Finder and Windows strip anyway: whitespace at either end, and dots at the end, in
    /// any mix with the whitespace. The ends are trimmed a scalar at a time, since a space or
    /// a dot after U+0D4E is part of one `Character` with it but is still stripped.
    static func sanitized(_ name: String, maxBytes: Int = maxStemBytes) -> String {
        let safe = prefix(String(name.lazy.map(safeCharacter)), maxBytes: maxBytes).unicodeScalars
        guard let first = safe.firstIndex(where: { !$0.isBlank }),
            let last = safe.lastIndex(where: { $0 != "." && !$0.isBlank })
        else {
            return "_"
        }
        return String(safe[first...last])
    }

    /// Checked a scalar at a time: a reserved character followed by a combining accent is one
    /// `Character`, and still splits a path
    private static func safeCharacter(_ character: Character) -> Character {
        let isUnsafe = character.unicodeScalars.contains { scalar in
            reserved.contains(scalar) || isControl(scalar)
        }
        return isUnsafe ? "_" : character
    }

    /// The characters `CharacterSet.controlCharacters` holds, general categories Cc and Cf,
    /// checked natively: that property builds a new bridged set on every access
    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
            case .control, .format: true
            default: false
        }
    }

    /// The longest run of whole characters from the start that fits in `maxBytes` of UTF-8
    private static func prefix(_ text: String, maxBytes: Int) -> String {
        guard text.utf8.count > maxBytes else {
            return text
        }
        var bytes = 0
        return String(
            text.prefix { character in
                bytes += character.utf8.count
                return bytes <= maxBytes
            })
    }
}
