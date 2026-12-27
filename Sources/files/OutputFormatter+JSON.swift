import ArgumentParser
import FP
import FilesKit
import Foundation

extension OutputFormatter {
    /// Prints a value as JSON to the standard output. The keys are sorted, so that the same result
    /// always gives the same text.
    ///
    /// - Throws: The exit code 2 if the value cannot be written as JSON.
    static func printJSON(_ value: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            print(String(decoding: try encoder.encode(value), as: UTF8.self))
        } catch {
            printDiagnostic(
                "Error: the result cannot be written as JSON: \(error.localizedDescription)")
            throw ExitCode(2)
        }
    }
}

/// The JSON form of the results of a sync or a copy.
struct TransferReport: Encodable {
    /// One operation. A key without a value is not in the JSON.
    struct Entry: Encodable {
        let type: String
        let path: String
        let left: String
        let right: String
        var reason: String?
        var newPath: String?
        var existingPath: String?
        var error: String?

        init(_ operation: FileOperation) {
            self.type = String(describing: operation.type)
            self.path = operation.relativePath
            self.left = operation.left ?? ""
            self.right = operation.right
            self.newPath = operation.newPath
        }
    }

    /// The number of operations.
    struct Summary: Encodable {
        let total: Int
        let succeeded: Int
        let failed: Int
    }

    let operations: [Entry]
    let failedOperations: [Entry]
    let summary: Summary

    init(_ results: [OperationResult]) {
        self.operations = results.operations.map { operation in
            var entry = Entry(operation)
            entry.reason = operation.reason
            entry.existingPath = operation.existingPath
            return entry
        }
        self.failedOperations = results.failedOperations.map { operation, error in
            var entry = Entry(operation)
            entry.error = error.localizedDescription
            return entry
        }
        self.summary = Summary(
            total: results.operations.count, succeeded: results.succeeded, failed: results.failed)
    }
}

/// The last result of each operation.
///
/// A sync reports an operation several times while it copies a large file.
struct LatestResults {
    /// The results, in the order in which the operations started.
    private(set) var all: [OperationResult] = []
    private var places: [FileOperation: Int] = [:]

    /// Adds a result. It replaces an earlier result of the same operation.
    mutating func add(_ result: OperationResult) {
        let operation = result.match(\.operation, \.operation)
        if let place = places[operation] {
            all[place] = result
        } else {
            places[operation] = all.count
            all.append(result)
        }
    }
}
