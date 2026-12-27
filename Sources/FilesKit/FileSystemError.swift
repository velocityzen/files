import Foundation

/// An error that occurs when an operation on a file or a directory fails.
public struct FileSystemError: Error, Sendable, Equatable, LocalizedError,
    CustomStringConvertible
{
    /// An operation on a file or a directory.
    public enum Operation: Sendable, Equatable {
        /// Read the attributes of an item, such as its size.
        case readAttributes
        /// Change the attributes of an item, such as its modification date.
        case setAttributes
        /// Read the content of a file.
        case read
        /// Write the content of a file.
        case write
        /// List the content of a directory.
        case list
        /// Create a directory.
        case createDirectory
        /// Copy an item.
        case copy
        /// Move an item.
        case move
        /// Delete an item.
        case remove
    }

    /// The reason why an operation failed.
    public enum Reason: Sendable, Equatable {
        /// There is no item at the path.
        case notFound
        /// The user does not have the permission for the operation.
        case permissionDenied
        /// An item with the same name already exists.
        case alreadyExists
        /// A part of the path is not a directory.
        case notADirectory
        /// The item is a directory, but the operation needs a file.
        case isADirectory
        /// The volume does not have enough free space.
        case outOfSpace
        /// The volume is read-only.
        case readOnlyVolume
        /// Another reason, as a text from the system.
        case other(String)
    }

    /// The operation that failed.
    public let operation: Operation
    /// The path of the item.
    public let path: String
    /// The new path of the item, if the operation is a copy or a move.
    public let destination: String?
    /// The reason why the operation failed.
    public let reason: Reason

    /// Creates an error.
    ///
    /// - Parameters:
    ///   - operation: The operation that failed.
    ///   - path: The path of the item.
    ///   - destination: The new path of the item, if the operation is a copy or a move.
    ///   - reason: The reason why the operation failed.
    public init(operation: Operation, path: String, destination: String? = nil, reason: Reason) {
        self.operation = operation
        self.path = path
        self.destination = destination
        self.reason = reason
    }

    /// A sentence with the operation, the path and the reason.
    public var description: String {
        let target = destination.map { "\(path) to \($0)" } ?? path
        return "Could not \(operation.verb) \(target): \(reason.description)"
    }

    /// A description of the error for the user. It is the same text as ``description``.
    public var errorDescription: String? {
        description
    }
}

extension FileSystemError.Operation {
    /// The words for the operation in an error message.
    fileprivate var verb: String {
        switch self {
            case .readAttributes: "read attributes of"
            case .setAttributes: "set attributes of"
            case .read: "read"
            case .write: "write"
            case .list: "list"
            case .createDirectory: "create directory"
            case .copy: "copy"
            case .move: "move"
            case .remove: "remove"
        }
    }
}

extension FileSystemError.Reason: CustomStringConvertible {
    /// Finds the reason of an error from Foundation or from the system.
    init(_ error: any Error) {
        self = Self.classify(error as NSError) ?? .other(error.localizedDescription)
    }

    /// Returns the reason for a known error code, or `nil` for an unknown one.
    private static func classify(_ error: NSError) -> Self? {
        if error.domain == NSPOSIXErrorDomain,
            let code = POSIXErrorCode(rawValue: Int32(error.code))
        {
            switch code {
                case .ENOENT: return .notFound
                case .EACCES, .EPERM: return .permissionDenied
                case .EEXIST: return .alreadyExists
                case .ENOTDIR: return .notADirectory
                case .EISDIR: return .isADirectory
                case .ENOSPC, .EDQUOT: return .outOfSpace
                case .EROFS: return .readOnlyVolume
                default: break
            }
        }

        if error.domain == NSCocoaErrorDomain {
            switch CocoaError.Code(rawValue: error.code) {
                case .fileNoSuchFile, .fileReadNoSuchFile: return .notFound
                case .fileReadNoPermission, .fileWriteNoPermission: return .permissionDenied
                case .fileWriteFileExists: return .alreadyExists
                case .fileWriteOutOfSpace: return .outOfSpace
                case .fileWriteVolumeReadOnly: return .readOnlyVolume
                default: break
            }
        }

        // A general error of Foundation often contains the POSIX error that caused it
        return (error.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap(classify)
    }

    /// A short text for an error message, such as `permission denied`.
    public var description: String {
        switch self {
            case .notFound: "no such file or directory"
            case .permissionDenied: "permission denied"
            case .alreadyExists: "an item with that name already exists"
            case .notADirectory: "part of the path is not a directory"
            case .isADirectory: "it is a directory"
            case .outOfSpace: "not enough space"
            case .readOnlyVolume: "the volume is read-only"
            case .other(let message): message
        }
    }
}
