import FilesKit
import Foundation

/// Prints one line per operation and rewrites it while the file is copied.
///
/// A terminal can only clear the row the cursor is on, so a line being rewritten is cut to fit
/// in one row. The full line is printed once, when the operation is over. Output that is not a
/// terminal gets only the full lines.
struct ProgressPrinter {
    /// Columns of the terminal, or nil when the output is not a terminal
    let width: () -> Int?
    let write: (String) -> Void

    private var current: (operation: FileOperation, bytes: Int64)?
    /// The row on screen is shorter than the full line
    private var isCut = false

    init(
        width: @escaping () -> Int? = terminalWidth,
        write: @escaping (String) -> Void = writeToStandardOutput
    ) {
        self.width = width
        self.write = write
    }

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

            // The comparison is no step of the copy. Its error is in the results.
            case .failure(let failure) where failure.operation.type == .compare: return
            case .failure(let failure):
                let full =
                    line(operation, bytes: 0) + " ❌ \(failure.error.localizedDescription)\n"
                write(width() == nil ? "\n" + full : "\r\u{001B}[K" + full)
                current = nil
                isCut = false
        }
    }

    /// Prints the full line of the last operation. Call it after the last result.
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

    private func line(_ operation: FileOperation, bytes: Int64) -> String {
        " \(operation.type) \(operation.pathDescription)" + size(bytes)
    }

    private func size(_ bytes: Int64) -> String {
        bytes > 0 ? " (\(formatBytes(bytes)))" : ""
    }

    /// The line, with the start of the path left out if it takes more than one row. The last
    /// column stays empty, because some terminals wrap as soon as it is filled.
    private func fitted(_ operation: FileOperation, bytes: Int64, width: Int) -> String {
        let full = line(operation, bytes: bytes)
        guard columns(full) >= width else {
            return full
        }

        let head = " \(operation.type) …"
        let tail = size(bytes)
        let path = operation.pathDescription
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

/// Columns a string takes in a terminal. East Asian characters and emoji take two, and
/// combining marks, which macOS file names often hold, take none.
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

private func terminalWidth() -> Int? {
    var size = winsize()
    guard ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &size) == 0, size.ws_col > 0 else {
        return nil
    }
    return Int(size.ws_col)
}

/// Writes without a buffer, so a line with no newline shows at once
private func writeToStandardOutput(_ text: String) {
    FileHandle.standardOutput.write(Data(text.utf8))
}

/// Formats bytes into a human-readable string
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
