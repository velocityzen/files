import FilesKit
import Foundation

/// Shows how far the reading of tags is. It comes before the first copy, and a memory card on a
/// slow reader takes a while. A terminal gets one row on stderr, which is cleared at the end, so
/// the results on stdout hold none of it.
struct TagProgress: Sendable {
    /// What the status says again once the tags are read
    let message: String
    /// Writes to the terminal, or nil if stderr is not one
    let write: (@Sendable (String) -> Void)?

    init(then message: String, write: (@Sendable (String) -> Void)? = Self.terminal) {
        self.message = message
        self.write = write
    }

    private static var terminal: (@Sendable (String) -> Void)? {
        guard isatty(STDERR_FILENO) != 0 else {
            return nil
        }
        return { FileHandle.standardError.write(Data($0.utf8)) }
    }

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
