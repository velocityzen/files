/// The patterns of a run, one at most for each kind of file. Files of a kind without a pattern
/// keep their own path.
public struct PathPatterns: Sendable, Equatable {
    private var patterns: [MediaKind: PathPattern]

    /// Of two patterns for one kind, the last is used
    public init(_ patterns: [PathPattern] = []) {
        self.patterns = Dictionary(patterns.map { ($0.kind, $0) }) { _, last in last }
    }

    public var isEmpty: Bool { patterns.isEmpty }

    public subscript(kind: MediaKind) -> PathPattern? {
        get { patterns[kind] }
        set { patterns[kind] = newValue }
    }

    /// The pattern for the file with this name or path
    func pattern(for path: String) -> PathPattern? {
        patterns.isEmpty ? nil : MediaKind(fileName: path).flatMap { patterns[$0] }
    }
}
