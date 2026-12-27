import Dispatch
import FilesKit
import Foundation

/// The signals that end a command, such as `SIGINT` after Ctrl-C.
enum Signals {
    /// Deletes the temporary files and stops FFmpeg before a signal ends the program.
    ///
    /// The program then ends because of the signal, so its exit status is the usual one. If the caller
    /// told the program to ignore a signal, as `nohup` does, the program continues to ignore it.
    static func cleanUpBeforeEnd() {
        _ = sources
    }

    private static let sources = [SIGINT, SIGTERM, SIGHUP].filter { !isIgnored($0) }.map(source)

    private static func source(for number: Int32) -> any DispatchSourceSignal {
        // Without this, the signal ends the program before the source receives it
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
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

    private static func isIgnored(_ number: Int32) -> Bool {
        var action = sigaction()
        sigaction(number, nil, &action)
        #if canImport(Darwin)
        let handler = action.__sigaction_u.__sa_handler
        #else
        let handler = action.__sigaction_handler.sa_handler
        #endif
        return unsafeBitCast(handler, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
    }
}
