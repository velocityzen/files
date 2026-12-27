import FilesKit
import Foundation
import ProgramStatus

/// Reports the status of a command to the terminal.
///
/// The reports use the Program Status Protocol (OSC 7501). A terminal with this protocol can show
/// the progress in its tab and send a notification when a long command ends. Other terminals ignore
/// the reports.
///
/// The reports go directly to the terminal and never to a redirected output. The environment
/// variable `FILES_STATUS` changes this. The value `off` turns the reports off, and a path appends
/// them to a file. If a report cannot be sent, nothing else happens.
enum Status {
    /// The name of the environment variable that changes where the reports go.
    static let environmentKey = "FILES_STATUS"

    private static let reporter = makeReporter(
        ProcessInfo.processInfo.environment[environmentKey])

    /// Reports that the command is running.
    ///
    /// - Parameters:
    ///   - message: The current step.
    ///   - progress: The completed part in percent, or `nil` if it is not known.
    static func working(_ message: String, progress: Int? = nil) {
        send(.working(StatusText.singleLine(message), progress: progress))
    }

    /// Reports that the command succeeded.
    ///
    /// Call this immediately before the command ends, so that the terminal keeps the message.
    static func done(_ message: String) {
        send(.done(StatusText.singleLine(message)))
    }

    /// Reports that the command failed.
    ///
    /// Call this immediately before the command ends, so that the terminal keeps the message.
    static func failed(_ message: String) {
        send(.error(StatusText.singleLine(message)))
    }

    /// Returns a function that calls `working` only if the message is different from the last one.
    ///
    /// Use it for a stream that can report the same file many times.
    static func workingOnChange() -> (String) -> Void {
        var last: String?
        return { message in
            guard message != last else {
                return
            }
            last = message
            working(message)
        }
    }

    /// Returns the result of a comparison, such as "Compared A and B: 3 differences".
    static func comparison(_ diff: DirectoryDifference, of subject: String) -> String {
        let differences = diff.onlyInLeft.count + diff.onlyInRight.count + diff.modified.count
        let summary = differences == 0 ? "no differences" : count(differences, "difference")
        return "Compared \(subject): \(summary)"
    }

    /// Returns the name of a file or a directory for a report, also for a path such as `.`.
    static func name(of path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.lastPathComponent
    }

    /// Returns a number with its noun, such as "1 track" or "2 tracks".
    static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }

    /// Creates the reporter for a value of the environment variable `FILES_STATUS`.
    ///
    /// - Parameter setting: `off`, the path of a file, or `nil` for the terminal.
    /// - Returns: The reporter, or `nil` if the reports are off or the file cannot be opened.
    static func makeReporter(_ setting: String?) -> ProgramStatusReporter? {
        switch setting {
            case "off":
                nil
            case let path? where !path.isEmpty:
                appending(to: path).map {
                    ProgramStatusReporter(app: "files", destination: .fileHandle($0))
                }
            default:
                ProgramStatusReporter(app: "files")
        }
    }

    /// Sends a report and ignores errors.
    private static func send(_ report: StatusReport) {
        _ = reporter?.send(report)
    }

    /// Opens a file to append to it, so that several commands can use the same file.
    ///
    /// This creates the file if it does not exist.
    private static func appending(to path: String) -> FileHandle? {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        return descriptor < 0 ? nil : FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}
