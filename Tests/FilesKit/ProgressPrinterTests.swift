import Testing

@testable import FilesKit
@testable import files

@Suite("Progress printer")
struct ProgressPrinterTests {
    private final class Output {
        var text = ""
    }

    private let clear = "\r\u{001B}[K"
    private let path = "Band/Album/01 - A Very Long Song Title That Does Not Fit.flac"

    private func result(_ bytes: Int64) -> OperationResult {
        .success(
            OperationSuccess(
                operation: FileOperation(
                    type: .copy, relativePath: path, left: nil, right: "/right"),
                bytesTransferred: bytes))
    }

    @Test("a long line is cut to one row, then printed in full once")
    func longLineIsCut() {
        let output = Output()
        var printer = ProgressPrinter(width: { 40 }, write: { output.text += $0 })

        printer.print(result(1))
        printer.print(result(2))
        let rows = output.text.components(separatedBy: clear).dropFirst()
        #expect(rows.count == 2)
        #expect(rows.allSatisfy { $0.count == 39 && $0.contains("…") && $0.hasSuffix(" B)") })

        printer.finish()
        #expect(output.text.hasSuffix("\(clear) + \(path) (2 B)"))
    }

    @Test("output that is not a terminal gets one full line and no escape codes")
    func pipeGetsFullLinesOnly() {
        let output = Output()
        var printer = ProgressPrinter(width: { nil }, write: { output.text += $0 })

        printer.print(result(1))
        printer.print(result(2))
        printer.finish()

        #expect(output.text == "\n + \(path) (2 B)")
    }
}
