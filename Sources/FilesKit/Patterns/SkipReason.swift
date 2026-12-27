import MusicTags

/// The reason why a comparison skipped an item.
///
/// A sync does not copy, change or delete a skipped item.
public enum SkipReason: Sendable, Equatable, CustomStringConvertible {
    /// The item is not a file or a folder. For example, it is a symbolic link or a named pipe.
    case notFileOrFolder
    /// The folder cannot be listed, so its content is not known.
    ///
    /// The text gives the reason, such as `permission denied`. If `hasPatterns` is `true`, a file
    /// in the folder can have its copy at any path on the right side.
    case closedFolder(String, hasPatterns: Bool)
    /// The file exists on both sides, but one of the two files cannot be read.
    ///
    /// The error contains the path of that file.
    case unreadableFile(FileSystemError)
    /// The file has no value for the tags that its pattern needs.
    case noValue(MissingTags)
    /// The tags of the file cannot be read.
    case unreadable(MediaTagsError)
    /// An ignore pattern matches this path, which is the new path of the file.
    case ignoredPath(String)
    /// Another file on the left side, with different content, has the same new path.
    case pathTaken(String, by: String)
    /// Another file on the left side, with the same content, has the same new path.
    case sameContent(String, as: String)
    /// The reason comes from a snapshot, which stores only the text.
    case recorded(String)

    /// A Boolean value that indicates whether the path of the copy on the right side is not known.
    ///
    /// If such a copy exists, it looks like a file that is only on the right side. A sync must not
    /// delete it.
    var isPathUnknown: Bool {
        switch self {
            case .noValue, .unreadable: true
            case .closedFolder(_, let hasPatterns): hasPatterns
            case .notFileOrFolder, .unreadableFile, .ignoredPath, .pathTaken, .sameContent,
                .recorded:
                false
        }
    }

    /// A description that can follow the path of the item.
    public var description: String {
        switch self {
            case .notFileOrFolder: "not a file or folder, such as a symbolic link"
            case .closedFolder(let reason, _): "the folder cannot be listed: \(reason)"
            case .unreadableFile(let error): error.description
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
