import FilesKit
import Foundation

/// Shows the progress while the tags of the files are read.
///
/// This occurs before the first copy and can take some time, for example with a slow memory card.
/// The progress is one row in the standard error output. The row disappears at the end.
struct TagProgress: Sendable {
    /// The status message for the time after all tags are read.
    let message: String
    /// Writes text to the terminal. It is `nil` if the standard error output is not a terminal.
    let write: (@Sendable (String) -> Void)?

    init(then message: String, write: (@Sendable (String) -> Void)? = Self.terminal) {
        self.message = message
        self.write = write
    }

    /// Writes text to the standard error output, if this is a terminal.
    private static var terminal: (@Sendable (String) -> Void)? {
        guard isatty(STDERR_FILENO) != 0 else {
            return nil
        }
        return { FileHandle.standardError.write(Data($0.utf8)) }
    }

    /// Shows the progress.
    ///
    /// - Parameters:
    ///   - read: The number of files whose tags are read.
    ///   - total: The number of all files.
    func show(read: Int, of total: Int) {
        if read < total {
            write?("\r\u{001B}[KReading tags: \(read) of \(total)")
            Status.working("Reading tags of \(total) files", progress: read * 100 / total)
        } else {
            write?("\r\u{001B}[K")
            Status.working(message)
        }
    }
}
