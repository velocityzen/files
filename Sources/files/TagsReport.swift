import FP
import FilesKit
import Foundation

/// What `files tags` says about one file
struct TagsReport {
    /// Why a file has no tags to show
    private struct Problem: Error {
        let description: String
    }

    private struct Content {
        let values: [(tag: PathTag, text: String)]
        /// Nil if there is no pattern
        let newPath: Result<String, MissingTags>?
    }

    private let path: String
    private let content: Result<Content, Problem>

    /// One report for each path. The files count together, as those of one copy do.
    static func all(_ paths: [String], patterns: PathPatterns) -> [TagsReport] {
        let files = paths.map(read)
        var counted = files.compactMap { try? $0.get().file }.countedTogether()[...]
        return zip(paths, files).map { path, file in
            TagsReport(
                path: path, patterns: patterns,
                file.map { kind, file in (kind, counted.popFirst() ?? file) })
        }
    }

    private static func read(_ path: String) -> Result<(kind: MediaKind, file: MediaFile), Problem>
    {
        Result.fromOptional(
            MediaKind(fileName: path),
            error: Problem(
                description: "it is not an image, music or video file that Files reads")
        )
        .bind { kind in
            MediaFile.read(kind, from: path)
                .mapError { Problem(description: $0.localizedDescription) }
        }
        .map { kind, file in (kind, file) }
    }

    private init(
        path: String, patterns: PathPatterns,
        _ file: Result<(kind: MediaKind, file: MediaFile), Problem>
    ) {
        self.path = path
        content = file.map { kind, file in
            Content(
                values: file.values,
                newPath: patterns[kind].map { pattern in pattern.path(for: file) })
        }
    }

    var isFailed: Bool {
        if case .failure = content { true } else { false }
    }

    // MARK: - Text

    var text: String {
        ([path] + lines.map { "  \(Self.printable($0))" }).joined(separator: "\n")
    }

    private var lines: [String] {
        switch content {
            case .failure(let problem): ["Error: \(problem.description)"]
            case .success(let content):
                content.values.map { "\($0.tag.rawValue): \($0.text)" }
                    + [content.newPath.map(Self.line)].compact()
        }
    }

    private static func line(_ newPath: Result<String, MissingTags>) -> String {
        switch newPath {
            case .success(let path): "new path: \(path)"
            case .failure(let missing): "no new path: \(missing.localizedDescription)"
        }
    }

    /// Without line ends, and without the characters that give orders to a terminal. The text
    /// of a tag comes from whoever made the file.
    private static func printable(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.map { scalar in
                    [.control, .lineSeparator, .paragraphSeparator]
                        .contains(scalar.properties.generalCategory) ? " " : scalar
                }))
    }

    // MARK: - JSON

    var json: [String: Any] {
        var entry: [String: Any] = ["path": path]
        switch content {
            case .failure(let problem): entry["error"] = problem.description
            case .success(let content):
                entry["tags"] = Dictionary(
                    content.values.map { ($0.tag.rawValue, $0.text) }, uniquingKeysWith: { $1 })
                switch content.newPath {
                    case .success(let path): entry["newPath"] = path
                    case .failure(let missing): entry["missingTags"] = missing.tags
                    case nil: break
                }
        }
        return entry
    }
}
