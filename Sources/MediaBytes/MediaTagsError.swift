import Foundation

/// Why the tags of a file could not be read. The descriptions leave out the path, so they can
/// follow it: "a.jpg: its tags are damaged".
public enum MediaTagsError: Error, Sendable, Equatable, LocalizedError {
    /// The file could not be opened or read
    case unreadable(String)
    /// The content is in none of the formats the library reads, whatever the name says
    case wrongKind
    /// A length or an offset in the file points outside it, or a value can't be what it claims
    case damaged
    /// Finding the tags takes more reading than any sound file needs
    case tooCostly

    public var errorDescription: String? {
        switch self {
            case .unreadable(let reason): "it could not be read: \(reason)"
            case .wrongKind: "its content is not in a supported format"
            case .damaged: "its tags are damaged"
            case .tooCostly: "finding its tags takes too much reading"
        }
    }
}
