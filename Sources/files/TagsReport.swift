import FP
import FilesKit
import Foundation

/// The result of `files tags` for one file.
struct TagsReport {
    /// The reason why the tags of a file cannot be read.
    private struct Problem: Error {
        let description: String
    }

    /// The tags of a file.
    private struct Content {
        /// The tags that have a value.
        let values: [(tag: PathTag, text: String)]
        /// The path that the pattern gives, or `nil` if there is no pattern.
        let newPath: Result<String, MissingTags>?
    }

    private let path: String
    private let content: Result<Content, Problem>

    /// Creates a report for each file.
    ///
    /// The numbers of the tracks get the same number of digits as in one copy of all these files.
    ///
    /// - Parameters:
    ///   - paths: The paths of the files.
    ///   - patterns: The patterns that give the new paths.
    static func all(_ paths: [String], patterns: PathPatterns) -> [TagsReport] {
        let files = paths.map(read)
        var counted = files.compactMap { try? $0.get().file }.countedTogether()[...]
        return zip(paths, files).map { path, file in
            TagsReport(
                path: path, patterns: patterns,
                file.map { kind, file in (kind, counted.popFirst() ?? file) })
        }
    }

    /// Reads the tags of one file.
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

    /// A Boolean value that indicates whether the file cannot be read.
    var isFailed: Bool {
        if case .failure = content { true } else { false }
    }

    // MARK: - Text

    /// The lines to print for the format `text`.
    var text: String {
        ([path] + lines.map { "  \($0)" }).map(OutputFormatter.printable)
            .joined(separator: "\n")
    }

    private var lines: [String] {
        switch content {
            case .failure(let problem): ["Error: \(problem.description)"]
            case .success(let content):
                content.values.map { "\($0.tag.rawValue): \($0.text)" }
                    + [content.newPath.map(Self.line)].compact()
        }
    }

    /// Returns the line with the new path, or with the tags that are missing.
    private static func line(_ newPath: Result<String, MissingTags>) -> String {
        switch newPath {
            case .success(let path): "new path: \(path)"
            case .failure(let missing): "no new path: \(missing.localizedDescription)"
        }
    }

    // MARK: - JSON

    /// The dictionary to print for the format `json`.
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
