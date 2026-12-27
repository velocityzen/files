import Dispatch
import Foundation
import Synchronization

/// The temporary items and the programs that must not stay when this program ends.
///
/// Usually, a bracket deletes a temporary item, and the code that starts a program waits for its end.
/// If a signal such as Ctrl-C ends this program, neither occurs. The command line therefore calls
/// ``end(then:)`` when it receives a signal.
package final class OngoingWork: Sendable {
    /// The work of this process.
    package static let shared = OngoingWork()

    private struct State {
        var paths: Set<String> = []
        var programs: Set<pid_t> = []
    }

    /// The time that ``end(then:)`` waits for a creation, for example on a volume that does not answer.
    private static let maximumWait = DispatchTimeInterval.seconds(1)

    private let state = Mutex(State())

    /// The creations and the programs that can make a new item at this moment.
    ///
    /// They enter only while they have the lock. If ``end(then:)`` has it, nothing new can enter.
    private let creations = DispatchGroup()

    /// Adds a temporary file or folder. Do this before you create it with ``creating(_:)``.
    func add(_ paths: [String]) {
        state.withLock { $0.paths.formUnion(paths) }
    }

    /// Removes a temporary file or folder, because it does not exist any more.
    func remove(_ paths: [String]) {
        state.withLock { $0.paths.subtract(paths) }
    }

    /// Runs a function that creates a temporary item, or moves an item to a temporary path.
    ///
    /// ``end(then:)`` waits until the function returns, but one second at most, and then deletes the
    /// item. If the end already started, the function does not run. The function must not call other
    /// methods of this type.
    func creating<Value>(_ body: () -> Value) -> Value {
        state.withLock { _ in creations.enter() }
        defer { creations.leave() }
        return body()
    }

    /// Starts a program. Call ``didEnd(_:)`` after its end.
    func start(_ program: Process) throws {
        try state.withLock { state in
            try program.run()
            creations.enter()
            state.programs.insert(program.processIdentifier)
        }
    }

    /// Removes a program that ended.
    func didEnd(_ program: Process) {
        creations.leave()
        _ = state.withLock { $0.programs.remove(program.processIdentifier) }
    }

    /// Runs a function that a signal must not interrupt.
    ///
    /// Use this only for work that needs almost no time, such as the change of a name. The function
    /// must not add or remove items.
    func withoutInterruption<Value>(_ body: () -> sending Value) -> sending Value {
        state.withLock { _ in body() }
    }

    /// Stops all programs, deletes all temporary items, and then ends this process.
    ///
    /// Work that tries to add or create an item, or to start a program, waits. Nothing new appears
    /// after the deletion.
    ///
    /// - Parameter exit: A function that ends the process.
    package func end(then exit: () -> Never) -> Never {
        state.withLock { state in
            // A program can catch each other signal and continue to write
            for program in state.programs {
                kill(program, SIGKILL)
            }
            // An item that does not exist yet cannot be deleted, so its creation must end first
            _ = creations.wait(timeout: .now() + Self.maximumWait)
            for path in state.paths where unlink(path) != 0 {
                try? FileManager.default.removeItem(atPath: path)
            }
            exit()
        }
    }
}
