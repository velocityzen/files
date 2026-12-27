import FP
import FilesKit

/// Reports the status of a sync or a copy to the terminal.
struct TransferStatus {
    /// The command that runs. It decides the words in the messages.
    enum Action {
        case sync
        case copy

        var verb: String {
            switch self {
                case .sync: "sync"
                case .copy: "copy"
            }
        }

        var running: String {
            switch self {
                case .sync: "Syncing"
                case .copy: "Copying"
            }
        }

        var finished: String {
            switch self {
                case .sync: "Synced"
                case .copy: "Copied"
            }
        }
    }

    let action: Action
    /// The names of the two directories, such as "Photos → Backup".
    let route: String

    init(_ action: Action, from source: String, to destination: String) {
        self.action = action
        self.route = "\(Status.name(of: source)) → \(Status.name(of: destination))"
    }

    /// The message while the command runs, such as "Copying Photos → Backup".
    var message: String { "\(action.running) \(route)" }

    /// Reports the start of the command. Call this before the comparison, which can take some time.
    func started() {
        Status.working(message)
    }

    /// Returns a function that reports the file of each result, once for each file.
    ///
    /// The function does nothing for a dry run, because a dry run changes no files.
    func fileReporter(dryRun: Bool) -> (OperationResult) -> Void {
        guard !dryRun else {
            return { _ in }
        }
        let working = Status.workingOnChange()
        return { result in
            Self.message(for: result.match(\.operation, \.operation)).map(working)
        }
    }

    /// Reports the end of the command.
    ///
    /// - Parameters:
    ///   - results: The last result of each operation.
    ///   - dryRun: Pass `true` if no file was changed.
    func finished(_ results: [OperationResult], dryRun: Bool) {
        let failures = results.failedOperations
        let operations = Status.count(results.count, "operation")
        if let failure = failures.first(where: { $0.operation.type == .compare }) {
            // The comparison failed, so there were no operations on files
            Status.failed(failure.error.localizedDescription)
        } else if !failures.isEmpty {
            Status.failed(
                "\(failures.count) of \(operations) failed \(action.running.lowercased()) \(route)")
        } else if results.isEmpty {
            Status.done("Nothing to \(action.verb): \(route)")
        } else if dryRun {
            Status.done("Dry run: \(operations) to \(action.verb) \(route)")
        } else {
            Status.done("\(action.finished) \(route): \(operations)")
        }
    }

    /// Returns the message for an operation, or `nil` if the operation changes no file.
    private static func message(for operation: FileOperation) -> String? {
        switch operation.type {
            case .copy: "Copying \(operation.relativePath)"
            case .update: "Updating \(operation.relativePath)"
            case .delete: "Deleting \(operation.relativePath)"
            case .info, .skip, .compare: nil
        }
    }
}
