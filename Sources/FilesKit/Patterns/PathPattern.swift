import FP
import Foundation

/// Where the copies of one kind of file go and what their names are, by what their tags say:
/// `{year}/{month}/{file}`
public struct PathPattern: Sendable, Equatable, CustomStringConvertible {
    enum Part: Sendable, Equatable {
        case text(String)
        /// The first of these tags that has a value, or else the text, if there is one
        case tags([FilteredTag], fallback: String?)
    }

    public let kind: MediaKind
    /// The pattern as it was written
    public let description: String
    /// The folders from the outermost in, then the file's name without its extension
    let names: [[Part]]

    /// Whether the path depends on when a file was last changed
    var needsModificationDate: Bool {
        hasTag { [.modifiedYear, .modifiedMonth, .modifiedDay].contains($0.tag) }
    }

    /// Whether the path depends on what is in a file, and not only on its name and date
    var needsTags: Bool {
        hasTag { ![.file, .modifiedYear, .modifiedMonth, .modifiedDay].contains($0.tag) }
    }

    /// Whether the path depends on the numbers of the other files of an album or a show
    var needsBiggestNumbers: Bool {
        hasTag(where: \.needsBiggest)
    }

    /// Looks in place, and makes no list of tags, because a scan asks this for every file
    private func hasTag(where isWanted: (FilteredTag) -> Bool) -> Bool {
        names.joined().contains { part in
            switch part {
                case .text: false
                case .tags(let tags, _): tags.contains(where: isWanted)
            }
        }
    }

    /// The path of a file's copy in the destination. The file's extension goes at its end as it
    /// is. A folder with no text is left out, such as `{disc:gt(1)}` for an album of one disc.
    /// The path depends on nothing but the pattern, the file, and the numbers of the files that
    /// `countedTogether` saw with it, so a second run over the same files finds the copies of the
    /// first.
    public func path(for file: MediaFile) -> Result<String, MissingTags> {
        let filled = names.map { $0.map { Self.fill($0, from: file) } }
        let missing = filled.joined().compactMap { text -> String? in
            if case .failure(let missing) = text { missing.tags.first } else { nil }
        }
        guard missing.isEmpty else {
            return .failure(MissingTags(tags: missing.uniqued()))
        }
        let texts = filled.map { $0.compactMap { try? $0.get() }.joined() }
        let suffix = FileName.split(file.name).pathExtension.map { ".\($0)" } ?? ""
        let folders = texts.dropLast().filter { !$0.isEmpty }.map {
            Self.name($0, maxBytes: FileName.maxBytes)
        }
        let name = texts.last.map {
            Self.name($0, maxBytes: max(1, FileName.maxBytes - suffix.utf8.count)) + suffix
        }
        return .success((folders + [name].compact()).joined(separator: "/"))
    }

    private static func fill(_ part: Part, from file: MediaFile) -> Result<String, MissingTags> {
        switch part {
            case .text(let text): .success(text)
            case .tags(let tags, let fallback):
                Result.fromOptional(
                    tags.lazy.compactMap { $0.text(in: file) }.first ?? fallback
                        // A tag with a condition is there to be left out
                        ?? (tags.contains(where: \.hasCondition) ? "" : nil)
                ) {
                    MissingTags(tags: [tags.map(\.tag.rawValue).joined(separator: "|")])
                }
        }
    }

    /// A name that every file system takes, that is not hidden, and that is written with the
    /// same bytes however the tag was
    private static func name(_ text: String, maxBytes: Int) -> String {
        let name = FileName.sanitized(
            text.precomposedStringWithCanonicalMapping, maxBytes: maxBytes)
        if name.unicodeScalars.first == "." {
            return Self.name("_" + String(name.unicodeScalars.dropFirst()), maxBytes: maxBytes)
        }
        // An accent at the start is one `Character` with the slash before it, and some letters
        // are one with a slash after them. Code that splits the path would then miss the slash.
        if ("/" + name).first != "/" {
            return Self.name("_" + name, maxBytes: maxBytes)
        }
        if (name + "/").last != "/" {
            return Self.name(String(name.unicodeScalars.dropLast()), maxBytes: maxBytes)
        }
        return name
    }
}

/// The tags that a pattern needs and a file has no value for
public struct MissingTags: Error, Sendable, Equatable, LocalizedError {
    /// As the pattern has them, such as `album_artist|artist`
    public let tags: [String]

    public init(tags: [String]) {
        self.tags = tags
    }

    public var errorDescription: String? {
        "no value for \(tags.map { "{\($0)}" }.joined(separator: ", "))"
    }
}

extension [String] {
    /// Without repeats, in the order of the first of each
    fileprivate func uniqued() -> [String] {
        reduce(into: []) { result, text in
            if !result.contains(text) { result.append(text) }
        }
    }
}
