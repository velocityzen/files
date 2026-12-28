import Bytes
import FileType
import Foundation

/// The reason why the tags of a file cannot be read.
///
/// The descriptions do not contain the path of the file. They are worded so that they can follow
/// it, for example `a.jpg: its tags are damaged`.
public enum MediaTagsError: Error, Sendable, Equatable, LocalizedError {
    /// The file cannot be opened or read. The text gives the reason, such as
    /// `permission denied`.
    case unreadable(String)
    /// The library does not support the format of the file.
    ///
    /// The content decides the format, not the file extension.
    case unsupportedFormat
    /// The file contains a length, an offset or a value that is not valid.
    case damaged
    /// The library stopped, because it read more of the file than an undamaged file needs.
    ///
    /// The limit protects your app from files that are made to keep a parser busy.
    case readLimitExceeded

    /// Creates the error of a tag library from the error of a read.
    @usableFromInline
    package init(_ error: ByteReaderError) {
        self =
            switch error {
                case .unreadable(let reason, _): .unreadable(reason)
                case .damaged: .damaged
                case .readLimitExceeded: .readLimitExceeded
            }
    }

    /// Creates the error of a tag library from the error of a search for the type of a file.
    @usableFromInline
    package init(_ error: FileTypeReadError) {
        self = .unreadable(error.reason)
    }

    /// A description that can follow the path of the file.
    public var errorDescription: String? {
        switch self {
            case .unreadable(let reason): "it could not be read: \(reason)"
            case .unsupportedFormat: "its content is not in a supported format"
            case .damaged: "its tags are damaged"
            case .readLimitExceeded: "finding its tags takes too much reading"
        }
    }
}
