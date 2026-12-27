import Foundation

/// The result of one operation of a sync.
public typealias OperationResult = Result<OperationSuccess, OperationError>

/// An operation that succeeded.
public struct OperationSuccess: Sendable {
    /// The operation.
    public let operation: FileOperation
    /// The number of bytes that the operation copied until now.
    public let bytesTransferred: Int64
}

/// An operation that failed.
public struct OperationError: Error, Sendable {
    /// The operation.
    public let operation: FileOperation
    /// The reason why the operation failed.
    public let error: Error

    /// A description of the error for the user.
    public var localizedDescription: String {
        "\(error.localizedDescription)"
    }
}
