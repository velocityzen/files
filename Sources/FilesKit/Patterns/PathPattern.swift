import FP
import Foundation

/// A template that gives a new path to a media file from its tags.
///
/// A pattern is a path in which tags are in braces, such as `{year}/{month}/{file}`. Each `/`
/// starts a new folder. The last part is the name of the file, without its extension.
///
/// ```swift
/// let result = PathPattern.parse("{album_artist|artist}/{album}/{track} {title}", for: .music)
/// if case .success(let pattern) = result {
///     print(pattern.path(for: file))  // .success("Artist/Album/03 Title.flac")
/// }
/// ```
///
/// Braces can contain more than one tag:
///
/// - `{album_artist|artist}` uses the first tag that has a value.
/// - `{album|"Singles"}` uses the text in quotes if the tag has no value.
/// - `{track:pad(3)}` applies a ``TagFilter`` to the value.
///
/// See ``PathTag`` for all tags. Write `\` before a brace, a quote, a `#` or a `\` that is part of
/// the text.
public struct PathPattern: Sendable, Equatable, CustomStringConvertible {
    /// One part of a folder name or a file name.
    enum Part: Sendable, Equatable {
        /// A text that is the same for each file.
        case text(String)
        /// The first of these tags that has a value, or else the fallback text, if there is one.
        case tags([FilteredTag], fallback: String?)
    }

    /// The kind of files for which the pattern is.
    public let kind: MediaKind
    /// The text of the pattern, as it was written.
    public let description: String
    /// The parts of each name in the path. The outermost folder comes first, and the name of the
    /// file comes last.
    let names: [[Part]]

    /// A Boolean value that indicates whether the path depends on the modification date of a file.
    var needsModificationDate: Bool {
        hasTag { [.modifiedYear, .modifiedMonth, .modifiedDay].contains($0.tag) }
    }

    /// A Boolean value that indicates whether the path depends on the tags inside a file, and not
    /// only on its name and its modification date.
    var needsTags: Bool {
        hasTag { ![.file, .modifiedYear, .modifiedMonth, .modifiedDay].contains($0.tag) }
    }

    /// A Boolean value that indicates whether the path depends on the numbers of the other files of
    /// an album or a show.
    var needsBiggestNumbers: Bool {
        hasTag(where: \.needsBiggest)
    }

    /// Returns `true` if a tag in the pattern meets a condition.
    ///
    /// This does not build an array of tags, because a scan calls it for each file.
    private func hasTag(where isWanted: (FilteredTag) -> Bool) -> Bool {
        names.joined().contains { part in
            switch part {
                case .text: false
                case .tags(let tags, _): tags.contains(where: isWanted)
            }
        }
    }

    /// Returns the new path of a file.
    ///
    /// The path keeps the extension of the file. Characters that are not permitted in a file name
    /// are replaced. If a folder in the pattern has no text, the path does not contain it. An
    /// example is the folder `{disc:gt(1)}` for an album with one disc.
    ///
    /// The same file always gets the same path, so a second run finds the copies of the first run.
    /// If the pattern uses the number of tracks, discs, seasons or episodes, call
    /// ``Swift/Array/countedTogether()`` on all files first.
    ///
    /// - Parameter file: The file with its tags.
    /// - Returns: The relative path with `/` between the names, or the tags that have no value.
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

    /// Returns the text of one part for a file.
    private static func fill(_ part: Part, from file: MediaFile) -> Result<String, MissingTags> {
        switch part {
            case .text(let text): .success(text)
            case .tags(let tags, let fallback):
                Result.fromOptional(
                    tags.lazy.compactMap { $0.text(in: file) }.first ?? fallback
                        // A tag with a condition is optional, so its text can be empty
                        ?? (tags.contains(where: \.hasCondition) ? "" : nil)
                ) {
                    MissingTags(tags: [tags.map(\.tag.rawValue).joined(separator: "|")])
                }
        }
    }

    /// Converts a text to a safe name for a file or a folder.
    ///
    /// The name is valid on all file systems and is not hidden. Texts that look the same give the
    /// same bytes, although tags can store letters with accents in different ways.
    ///
    /// - Parameters:
    ///   - text: The text from the pattern.
    ///   - maxBytes: The maximum length of the name in UTF-8.
    private static func name(_ text: String, maxBytes: Int) -> String {
        let name = FileName.sanitized(
            text.precomposedStringWithCanonicalMapping, maxBytes: maxBytes)
        if name.unicodeScalars.first == "." {
            return Self.name("_" + String(name.unicodeScalars.dropFirst()), maxBytes: maxBytes)
        }
        // An accent at the start of a name combines with the slash before it to one `Character`.
        // Some letters at the end combine with the slash after them. Code that splits the path at
        // each slash does not find such a slash.
        if ("/" + name).first != "/" {
            return Self.name("_" + name, maxBytes: maxBytes)
        }
        if (name + "/").last != "/" {
            return Self.name(String(name.unicodeScalars.dropLast()), maxBytes: maxBytes)
        }
        return name
    }
}

/// An error that lists the tags for which a file has no value, although its pattern needs them.
public struct MissingTags: Error, Sendable, Equatable, LocalizedError {
    /// The tags as they are in the pattern, without the braces, such as `album_artist|artist`.
    public let tags: [String]

    /// Creates an error for tags that have no value.
    ///
    /// - Parameter tags: The tags as they are in the pattern, without the braces.
    public init(tags: [String]) {
        self.tags = tags
    }

    /// A description that names the missing tags, such as `no value for {artist}`.
    public var errorDescription: String? {
        "no value for \(tags.map { "{\($0)}" }.joined(separator: ", "))"
    }
}

extension [String] {
    /// Returns the texts without duplicates, in the order in which they first occur.
    fileprivate func uniqued() -> [String] {
        reduce(into: []) { result, text in
            if !result.contains(text) { result.append(text) }
        }
    }
}
