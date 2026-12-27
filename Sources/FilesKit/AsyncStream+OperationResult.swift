extension AsyncStream where Element == OperationResult {
    /// Creates a stream that reports one failed operation and then ends.
    static func fastFail(on operation: FileOperation, with error: Error)
        -> AsyncStream<OperationResult>
    {
        return AsyncStream<OperationResult> { continuation in
            continuation.failure(operation: operation, error: error)
            continuation.finish()
        }
    }

    /// Creates a stream that reports each operation as successful, for a preview without changes.
    ///
    /// - Parameters:
    ///   - operations: The operations that are possible.
    ///   - failures: The operations that are not possible, each with its error.
    static func flush(operations: [FileOperation], failures: [OperationError])
        -> AsyncStream<OperationResult>
    {
        return AsyncStream<OperationResult> { continuation in
            for failure in failures {
                continuation.yield(.failure(failure))
            }
            for operation in operations {
                // A preview copies no bytes
                continuation.success(operation: operation, bytesTransferred: 0)
            }
            continuation.finish()
        }
    }
}

extension AsyncStream.Continuation where Element == OperationResult {
    /// Reports an operation that succeeded, with the number of bytes that it copied.
    func success(operation: FileOperation, bytesTransferred: Int64) {
        yield(.success(OperationSuccess(operation: operation, bytesTransferred: bytesTransferred)))
    }

    /// Reports an operation that failed, with its error.
    func failure(operation: FileOperation, error: Error) {
        yield(.failure(OperationError(operation: operation, error: error)))
    }
}
