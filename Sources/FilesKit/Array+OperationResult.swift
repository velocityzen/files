/// Helper extensions for working with operation results. A large copy reports its progress
/// as successes for the same operation before its final result, so these count only each
/// operation's last result.
extension Array where Element == OperationResult {
    public var succeeded: Int {
        finalResults.filter {
            if case .success = $0 { return true }; return false
        }.count
    }

    public var failed: Int {
        finalResults.filter {
            if case .failure = $0 { return true }; return false
        }.count
    }

    /// Each operation's last result, in the order of those results
    var finalResults: [OperationResult] {
        var seen = Set<FileOperation>()
        return reversed().filter { seen.insert($0.operation).inserted }.reversed()
    }

    public var failedOperations: [(operation: FileOperation, error: Error)] {
        finalResults.compactMap {
            if case .failure(let opError) = $0 {
                return (opError.operation, opError.error)
            }
            return nil
        }
    }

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
    /// The operation this result is for
    var operation: FileOperation {
        switch self {
            case .success(let success): success.operation
            case .failure(let failure): failure.operation
        }
    }
}
