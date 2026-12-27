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

    private let state = Mutex(State())

    /// Adds a temporary file or folder. Do this before you create it.
    func add(_ paths: [String]) {
        state.withLock { $0.paths.formUnion(paths) }
    }

    /// Removes a temporary file or folder, because it does not exist any more.
    func remove(_ paths: [String]) {
        state.withLock { $0.paths.subtract(paths) }
    }

    /// Starts a program. Call ``didEnd(_:)`` after its end.
    func start(_ program: Process) throws {
        try state.withLock { state in
            try program.run()
            state.programs.insert(program.processIdentifier)
        }
    }

    /// Removes a program that ended.
    func didEnd(_ program: Process) {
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
    /// Work that tries to add an item or to start a program waits, so nothing new appears.
    ///
    /// - Parameter exit: A function that ends the process.
    package func end(then exit: () -> Never) -> Never {
        state.withLock { state in
            // A program can catch each other signal and continue to write
            for program in state.programs {
                kill(program, SIGKILL)
            }
            for path in state.paths where unlink(path) != 0 {
                try? FileManager.default.removeItem(atPath: path)
            }
            exit()
        }
    }
}
