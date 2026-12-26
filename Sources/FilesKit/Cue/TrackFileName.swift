import FP
import Foundation

/// Safe, unique file names for cut tracks
enum TrackFileName {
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
        return "\(FileName.sanitized(stem)).\(pathExtension)"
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

    /// The title, or nil when it holds nothing but whitespace and dots: `FileName.sanitized` strips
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
}
