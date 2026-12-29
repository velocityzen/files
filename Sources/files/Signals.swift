import Dispatch
import FilesKit
import Foundation
import Synchronization

/// The signals that end a command, such as `SIGINT` after Ctrl-C.
enum Signals {
    /// Deletes the temporary files and stops FFmpeg before a signal ends the program.
    ///
    /// The program then ends because of the signal, so its exit status is the usual one. If the caller
    /// told the program to ignore a signal, as `nohup` does, the program continues to ignore it.
    static func cleanUpBeforeEnd() {
        sources.withLock { sources in
            // After the first call, the program ignores the usual effect of these signals, so a
            // second call adds nothing
            for number in [SIGINT, SIGTERM, SIGHUP] where !isIgnored(number) {
                sources.append(source(for: number))
            }
        }
    }

    /// The sources of the signals. A source works only as long as something keeps it.
    ///
    /// On Linux, a source is not `Sendable`, so a lock protects them.
    private static let sources = Mutex<[any DispatchSourceSignal]>([])

    /// The queue that receives the signals.
    ///
    /// On Linux, the tasks of Swift use the threads of the global queues. A comparison can keep all of
    /// them busy, and a signal must not wait for it.
    private static let queue = DispatchQueue(label: "com.2dubs.files.signals")

    private static func source(for number: Int32) -> sending any DispatchSourceSignal {
        // Without this, the signal ends the program before the source receives it
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
        source.setEventHandler {
            OngoingWork.shared.end { endProgram(with: number) }
        }
        source.resume()
        return source
    }

    /// Ends the program with a signal, as if the program did not handle it.
    private static func endProgram(with number: Int32) -> Never {
        signal(number, SIG_DFL)
        // The threads of Dispatch block all signals, so use a different thread
        Thread.detachNewThread {
            var signals = sigset_t()
            sigemptyset(&signals)
            sigaddset(&signals, number)
            pthread_sigmask(SIG_UNBLOCK, &signals, nil)
            raise(number)
        }
        sleep(5)
        // The signal ends the program before this line
        _exit(128 + number)
    }

    /// Returns `true` if this process ignores a signal.
    static func isIgnored(_ number: Int32) -> Bool {
        var action = sigaction()
        sigaction(number, nil, &action)
        #if canImport(Darwin)
        let handler = action.__sigaction_u.__sa_handler
        #elseif canImport(Musl)
        // The C library of the static programs for Linux
        let handler = action.__sa_handler.sa_handler
        #else
        let handler = action.__sigaction_handler.sa_handler
        #endif
        return unsafeBitCast(handler, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
    }
}
