extension Array where Element == OperationResult {
    /// The number of operations that succeeded.
    ///
    /// The copy of a large file reports its progress as several successful results before the last
    /// one. All properties here use only the last result of each operation.
    public var succeeded: Int {
        finalResults.filter {
            if case .success = $0 { return true }; return false
        }.count
    }

    /// The number of operations that failed.
    public var failed: Int {
        finalResults.filter {
            if case .failure = $0 { return true }; return false
        }.count
    }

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
    public var operations: [FileOperation] {
        finalResults.map { result in
            switch result {
                case .success(let success): return success.operation
                case .failure(let failure): return failure.operation
            }
        }
    }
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
