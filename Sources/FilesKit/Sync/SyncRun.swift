import Foundation

/// Runs the steps and returns a stream of their results.
func runStream(of steps: [SyncStep]) -> AsyncStream<OperationResult> {
    AsyncStream<OperationResult> { continuation in
        let task = Task {
            await run(steps, with: continuation)
        }
        // If nobody reads the stream any more, the sync must stop
        continuation.onTermination = { termination in
            if case .cancelled = termination {
                task.cancel()
            }
        }
    }
}

/// Runs steps one after another, until the task is canceled.
private func run(
    _ steps: [SyncStep],
    with continuation: AsyncStream<OperationResult>.Continuation
) async {
    defer {
        continuation.finish()
    }

    var cleanFolders: Set<String> = []
    for step in steps {
        if Task.isCancelled {
            return
        }
        // An interrupted sync leaves its temporary file in a folder to which this sync copies again
        for folder in step.changedFolders where cleanFolders.insert(folder).inserted {
            await detached { removeAbandonedFiles(in: folder) }
        }
        switch step {
            case .operation(let operation):
                await detached { run(operation, with: continuation) }
            case .failure(let error):
                continuation.yield(.failure(error))
            case .folderNames(let names, let oldFiles, let directory):
                await detached { renameFolders(names, holdingOnly: oldFiles, in: directory) }
            case .replacement(let replacement):
                let state = await detached { copyNewFile(of: replacement, with: continuation) }
                if Task.isCancelled {
                    return
                }
                await detached { deleteOldFile(of: replacement, after: state, with: continuation) }
            case .blockedReplacements(let replacements, let directory):
                await detached { runBlocked(replacements, in: directory, with: continuation) }
        }
    }
}

/// Runs work in a task that a cancellation does not stop, and waits for it.
private func detached<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
    // A detached task does not inherit task-local values, so pass the switch for clones to it
    let cloning = Cloning.isEnabled
    return await Task.detached { Cloning.$isEnabled.withValue(cloning, operation: work) }.value
}

/// Runs one operation and reports its result.
private func run(
    _ operation: FileOperation,
    with continuation: AsyncStream<OperationResult>.Continuation
) {
    switch operation.type {
        case .copy, .update:
            copyOperation(for: operation, with: continuation)
        case .delete:
            continuation.yield(deleteOperation(for: operation))
        case .info, .skip, .compare:
            continuation.success(operation: operation, bytesTransferred: 0)
    }
}
