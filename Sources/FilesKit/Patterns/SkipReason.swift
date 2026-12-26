import MusicTags

/// Why a comparison left an item out, and a sync leaves it alone
public enum SkipReason: Sendable, Equatable, CustomStringConvertible {
    /// It is a symbolic link, a named pipe or another item that holds no content to compare
    case notFileOrFolder
    /// The folder can't be listed, for this reason, so nobody knows what is in it. With
    /// patterns, a file in it can have its copy anywhere on the right.
    case closedFolder(String, hasPatterns: Bool)
    /// The file has no value for tags that its pattern needs
    case noValue(MissingTags)
    /// The tags of the file can't be read
    case unreadable(MediaTagsError)
    /// An ignore pattern matches the path that the pattern gives
    case ignoredPath(String)
    /// Another file in the left, with other content, gets the same path
    case pathTaken(String, by: String)
    /// Another file in the left, with the same content, gets the same path
    case sameContent(String, as: String)
    /// A reason in a snapshot
    case recorded(String)

    /// Whether the file has a path on the right that nobody knows. The file that is there
    /// looks like one that the left doesn't have.
    var isPathUnknown: Bool {
        switch self {
            case .noValue, .unreadable: true
            case .closedFolder(_, let hasPatterns): hasPatterns
            case .notFileOrFolder, .ignoredPath, .pathTaken, .sameContent, .recorded: false
        }
    }

    public var description: String {
        switch self {
            case .notFileOrFolder: "not a file or folder, such as a symbolic link"
            case .closedFolder(let reason, _): "the folder cannot be listed: \(reason)"
            case .noValue(let missing): missing.localizedDescription
            case .unreadable(let error): error.localizedDescription
            case .ignoredPath(let path): "an ignore pattern matches its new path \(path)"
            case .pathTaken(let path, let other):
                "its new path \(path) is taken by \(other), a different file"
            case .sameContent(let path, let other):
                "the same as \(other), which has the new path \(path)"
            case .recorded(let reason): reason
        }
    }
}
