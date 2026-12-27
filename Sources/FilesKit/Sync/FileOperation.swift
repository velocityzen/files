import Foundation

/// An operation of a sync on one file.
public struct FileOperation: Sendable, Equatable, Hashable {
    /// The type of an operation.
    public enum OperationType: Sendable, CustomStringConvertible {
        /// Copy a file that the other side does not have.
        case copy
        /// Delete a file that exists only on the right side.
        case delete
        /// Replace a file with the version from the other side.
        case update
        /// Report a file that exists only on the right side, and change nothing.
        case info
        /// Leave a file as it is. ``FileOperation/reason`` says why.
        case skip
        /// Compare the two directories. An operation of this type is only for an error that occurs
        /// before the first change.
        case compare

        /// The symbol of the operation in the output of a command, such as `+` for a copy.
        public var description: String {
            switch self {
                case .copy: "+"
                case .delete: "-"
                case .update: "^"
                case .info: "i"
                case .skip: "!"
                case .compare: "❌"
            }
        }
    }

    /// The type of the operation.
    public let type: OperationType
    /// The path of the file, relative to its directory.
    ///
    /// For an operation of the type ``OperationType/compare``, this is the text of the error.
    public let relativePath: String
    /// The absolute path of the file to read, or `nil` if the operation reads no file.
    ///
    /// In a two-way sync, this file can be on the right side, because the sync can copy in both
    /// directions.
    public let left: String?
    /// The absolute path of the file to write or to delete.
    public let right: String
    /// The reason why the sync leaves the file as it is, for the type ``OperationType/skip``.
    public internal(set) var reason: String? = nil
    /// The relative path that a pattern gives the copy, or `nil` if the path does not change.
    public internal(set) var newPath: String? = nil
    /// The relative path of a file in the destination that already has the same content.
    ///
    /// The sync looks for such a file only in a dry run, and only for a copy with a new path. It
    /// tells the user that the destination gets the same content twice.
    public internal(set) var existingPath: String? = nil
    /// A Boolean value that indicates whether an update replaces the file that was compared.
    ///
    /// It is `false` for a one-way update of two files with different names. The new file then gets
    /// the name of the left file, and the right file stays. Like a copy, this update never replaces
    /// a file.
    var replacesComparedFile = true

    /// The relative path of the file, with its new path if a pattern gives it one.
    ///
    /// For example: `DCIM/IMG_0001.JPG -> 2026/IMG_0001.JPG`
    public var pathDescription: String {
        relativePath.arrow(to: newPath)
    }

    /// Creates an operation that represents an error of the whole comparison.
    ///
    /// - Parameters:
    ///   - leftPath: The path of the left directory.
    ///   - rightPath: The path of the right directory.
    ///   - error: The text of the error, which becomes the ``relativePath``.
    public static func compareOperation(leftPath: String, rightPath: String, error: String)
        -> FileOperation
    {
        FileOperation(
            type: .compare,
            relativePath: error,
            left: leftPath,
            right: rightPath
        )
    }
}

extension [FileOperation] {
    /// Returns the operations in the order of their paths.
    ///
    /// This sorts the indexes of the array, not the operations. A sort of the operations is slower,
    /// because each comparison copies all fields of two operations.
    func sortedByPath() -> [FileOperation] {
        indices.sorted { self[$0].relativePath < self[$1].relativePath }.map { self[$0] }
    }
}

extension String {
    /// Returns the path with its new path, such as `old -> new`.
    ///
    /// - Parameter newPath: The new path. If it is `nil` or the same path, the result has no arrow.
    package func arrow(to newPath: String?) -> String {
        newPath.map { $0 == self ? self : "\(self) -> \($0)" } ?? self
    }
}
