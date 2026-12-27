import FP
import Foundation

/// Makes safe and unique file names for the tracks of a cue sheet.
enum TrackFileName {
    /// Returns the number of digits for all track numbers.
    ///
    /// The result is at least 2. It is larger if a track has a number over 99.
    static func numberWidth(_ numbers: [Int]) -> Int {
        max(2, String(numbers.max() ?? 0).count)
    }

    /// Makes the file name of a track.
    ///
    /// The name has one of these forms:
    ///
    /// - `03 - Title.flac`
    /// - `03 - Performer - Title.flac`, if the track has a performer of its own.
    /// - `03 - Track 03.flac`, if the title is missing or has only white space and dots.
    ///
    /// - Parameters:
    ///   - number: The number of the track.
    ///   - width: The minimum number of digits of the number.
    ///   - performer: The performer, or `nil` to leave it out.
    ///   - title: The title of the track.
    ///   - pathExtension: The extension of the file, without the dot.
    static func make(
        number: Int, width: Int, performer: String?, title: String?, extension pathExtension: String
    ) -> String {
        let stem = stem(number: number, width: width, performer: performer, title: title)
        return "\(FileName.sanitized(stem)).\(pathExtension)"
    }

    /// Makes the file name of a track without its extension. The name can have unsafe characters.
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

    /// Returns the text, or `nil` if it has only white space.
    private static func nonBlank(_ text: String) -> String? {
        text.unicodeScalars.allSatisfy(\.isBlank) ? nil : text
    }

    /// Returns the title, or `nil` if it has only white space and dots.
    ///
    /// ``FileName/sanitized(_:maxBytes:)`` removes these characters at the end of a name, so
    /// nothing of such a title is left.
    private static func usableTitle(_ text: String) -> String? {
        text.unicodeScalars.allSatisfy { $0.isBlank || $0 == "." } ? nil : text
    }

    /// Makes all names different, so that no track replaces another.
    ///
    /// If a name repeats, this adds a number to it, such as `Title (2).flac`. The letter case of
    /// the names does not matter.
    static func deduplicated(_ names: [String]) -> [String] {
        names.reduce(into: (names: [String](), used: Set<String>())) { result, name in
            let unique = uniqueName(name, avoiding: result.used)
            result.names.append(unique)
            result.used.insert(unique.lowercased())
        }
        .names
    }

    /// Returns the name, or the name with a number if it is already used.
    private static func uniqueName(_ name: String, avoiding used: Set<String>) -> String {
        guard used.contains(name.lowercased()) else {
            return name
        }
        let stem = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        // Only `used.count` numbers can be taken, so the search always ends
        return (2...).lazy.map { "\(stem) (\($0)).\(pathExtension)" }
            .first { !used.contains($0.lowercased()) } ?? name
    }
}
