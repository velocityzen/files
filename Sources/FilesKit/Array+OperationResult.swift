extension Array where Element == OperationResult {
    /// The number of operations that succeeded.
    ///
    /// The copy of a large file reports its progress as several successful results before the last
    /// one. All properties here use only the last result of each operation.
    public var succeeded: Int { finalResults.count - failed }

    /// The number of operations that failed.
    public var failed: Int { failedOperations.count }

    /// The last result of each operation, in the order of the results.
    var finalResults: [OperationResult] {
        var seen = Set<FileOperation>()
        return reversed().filter { seen.insert($0.operation).inserted }.reversed()
    }

    /// The operations that failed, each with its error.
    public var failedOperations: [(operation: FileOperation, error: Error)] {
        finalResults.compactMap {
            if case .failure(let opError) = $0 {
                return (opError.operation, opError.error)
            }
            return nil
        }
    }

    /// All operations, in the order of their last results.
    public var operations: [FileOperation] { finalResults.map(\.operation) }
}

extension OperationResult {
    /// The operation to which this result belongs.
    var operation: FileOperation {
        switch self {
            case .success(let success): success.operation
            case .failure(let failure): failure.operation
        }
    }
}
