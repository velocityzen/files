/// A set of patterns with at most one ``PathPattern`` for each kind of media file.
///
/// Pass the patterns to a comparison or a sync to give new paths to the files. Files of a kind
/// without a pattern keep their path.
///
/// ```swift
/// var patterns = PathPatterns()
/// patterns[.image] = try PathPattern.parse("{year}/{month}/{file}", for: .image).get()
/// ```
public struct PathPatterns: Sendable, Equatable {
    private var patterns: [MediaKind: PathPattern]

    /// Creates a set of patterns.
    ///
    /// - Parameter patterns: The patterns. If two are for the same kind, the last one counts.
    public init(_ patterns: [PathPattern] = []) {
        self.patterns = Dictionary(patterns.map { ($0.kind, $0) }) { _, last in last }
    }

    /// A Boolean value that indicates whether there are no patterns.
    public var isEmpty: Bool { patterns.isEmpty }

    /// The pattern for a kind of media file, or `nil` if there is none.
    public subscript(kind: MediaKind) -> PathPattern? {
        get { patterns[kind] }
        set { patterns[kind] = newValue }
    }

    /// Returns the pattern for a file, or `nil` if there is none for its kind.
    ///
    /// - Parameter path: The name or the path of the file.
    func pattern(for path: String) -> PathPattern? {
        patterns.isEmpty ? nil : MediaKind(fileName: path).flatMap { patterns[$0] }
    }
}
