import FilesKit
import Foundation

/// Prints one line for each operation, and updates the line while the file is copied.
///
/// A terminal can clear only the row of the cursor. A line that changes is therefore shortened to
/// one row. The full line appears when the operation is complete. If the output is not a terminal,
/// this prints only the full lines.
struct ProgressPrinter {
    /// Returns the number of columns of the terminal, or `nil` if the output is not a terminal.
    let width: () -> Int?
    /// Writes text to the output.
    let write: (String) -> Void

    /// The last operation, with the number of bytes that it copied.
    private var current: (operation: FileOperation, bytes: Int64)?
    /// A Boolean value that indicates whether the current line is shortened.
    private var isCut = false

    init(
        width: @escaping () -> Int? = terminalWidth,
        write: @escaping (String) -> Void = writeToStandardOutput
    ) {
        self.width = width
        self.write = write
    }

    /// Shows a result. Several results of the same operation change the same line.
    mutating func print(_ result: OperationResult) {
        let operation = result.match(\.operation, \.operation)
        if current?.operation != operation {
            finish()
            if width() != nil {
                write("\n")
            }
        }

        switch result {
            case .success(let success):
                current = (operation, success.bytesTransferred)
                if let width = width() {
                    let full = line(operation, bytes: success.bytesTransferred)
                    let row = fitted(operation, bytes: success.bytesTransferred, width: width)
                    isCut = row != full
                    write("\r\u{001B}[K" + row)
                }

            // The comparison is not an operation on a file. The summary shows its error.
            case .failure(let failure) where failure.operation.type == .compare: return
            case .failure(let failure):
                let reason = OutputFormatter.printable(failure.error.localizedDescription)
                let full = line(operation, bytes: 0) + " ❌ \(reason)\n"
                write(width() == nil ? "\n" + full : "\r\u{001B}[K" + full)
                current = nil
                isCut = false
        }
    }

    /// Prints the full line of the last operation. Call this after the last result.
    mutating func finish() {
        guard let current else {
            return
        }

        let full = line(current.operation, bytes: current.bytes)
        if width() == nil {
            write("\n" + full)
        } else if isCut {
            write("\r\u{001B}[K" + full)
        }

        self.current = nil
        isCut = false
    }

    /// Returns the full line of an operation.
    private func line(_ operation: FileOperation, bytes: Int64) -> String {
        " \(operation.type) \(path(operation))" + size(bytes)
    }

    /// Returns the path of an operation without control characters, because these can change the
    /// state of the terminal.
    private func path(_ operation: FileOperation) -> String {
        OutputFormatter.printable(operation.pathDescription)
    }

    /// Returns the size in parentheses, or an empty text for zero bytes.
    private func size(_ bytes: Int64) -> String {
        bytes > 0 ? " (\(formatBytes(bytes)))" : ""
    }

    /// Returns the line of an operation, without the start of the path if the line is too long.
    ///
    /// The last column stays empty, because some terminals start a new row when it is full.
    private func fitted(_ operation: FileOperation, bytes: Int64, width: Int) -> String {
        let full = line(operation, bytes: bytes)
        guard columns(full) >= width else {
            return full
        }

        let head = " \(operation.type) …"
        let tail = size(bytes)
        let path = path(operation)
        var room = width - 1 - columns(head) - columns(tail)
        var start = path.endIndex
        while start > path.startIndex {
            let previous = path.index(before: start)
            room -= columns(String(path[previous]))
            if room < 0 {
                break
            }
            start = previous
        }

        return head + path[start...] + tail
    }
}

/// Returns the number of columns that a text needs in a terminal.
///
/// East Asian characters and emoji need two columns. Combining marks, such as the accents in many
/// file names on macOS, need none.
func columns(_ text: String) -> Int {
    text.reduce(0) { total, character in
        guard let first = character.unicodeScalars.first else {
            return total
        }

        let isWide =
            first.properties.isEmojiPresentation
            || character.unicodeScalars.contains("\u{FE0F}")
            || [
                0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF,
                0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x20000...0x3FFFD,
            ].contains { $0.contains(Int(first.value)) }

        return total + (isWide ? 2 : 1)
    }
}

/// Returns the number of columns of the terminal, or `nil` if the output is not a terminal.
private func terminalWidth() -> Int? {
    var size = winsize()
    guard ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &size) == 0, size.ws_col > 0 else {
        return nil
    }
    return Int(size.ws_col)
}

/// Writes text without a buffer, so that a line without a line break appears immediately.
private func writeToStandardOutput(_ text: String) {
    FileHandle.standardOutput.write(Data(text.utf8))
}

/// Returns a number of bytes as text for people, such as `1.50 MB`.
private func formatBytes(_ bytes: Int64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var size = Double(bytes)
    var unitIndex = 0

    while size >= 1024 && unitIndex < units.count - 1 {
        size /= 1024
        unitIndex += 1
    }

    if unitIndex == 0 {
        return "\(Int(size)) \(units[unitIndex])"
    } else {
        return String(format: "%.2f %@", size, units[unitIndex])
    }
}
