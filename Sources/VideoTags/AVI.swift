import Bytes
import BytesReader
import FP

/// Reads the tags of AVI files, which are RIFF files with the tags in two lists.
enum AVI {
    /// Reads the tags of a file.
    ///
    /// The `hdrl` list has the date at which the camera recorded the video. The `INFO` list has the
    /// title, and the date at which the file was created.
    static func tags(in file: ByteSection) -> Result<VideoTags, ByteReaderError> {
        file.form()
            .flatMap { form in form.chunks(layout: .riff) }
            .bind { chunks in chunks.list(ofType: "hdrl").map { $0 ?? [] } }
            .bind { chunks, _ in chunks.list(ofType: "INFO").map { $0 ?? [] } }
            .flatMap { _, header, info in
                header.text(of: "IDIT")
                    .bind { _ in info.text(of: "ICRD") }
                    .bind { _, _ in info.text(of: "INAM") { $0.latin1OrWindowsText } }
            }
            .map { recorded, created, title in
                VideoTags(
                    title: title,
                    captureDate: recorded.flatMap(date) ?? created.flatMap(date))
            }
    }

    /// Decodes a date in one of the two forms that cameras write: `2009/10/27 12:14:34` or
    /// `Mon Mar 10 15:04:43 2003`.
    private static func date(_ text: String) -> CaptureDate? {
        CaptureDate(text) ?? dateInCFormat(text)
    }

    /// Decodes a date such as `Mon Mar 10 15:04:43 2003`, the form of the C function `asctime`.
    private static func dateInCFormat(_ text: String) -> CaptureDate? {
        let months = [
            "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC",
        ]
        let parts = text.uppercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let numbers = parts.dropFirst(2).compactMap { Int($0) }
        guard parts.count == 7, numbers.count == 5, let month = months.firstIndex(of: parts[1])
        else {
            return nil
        }
        return CaptureDate(
            year: numbers[4], month: month + 1, day: numbers[0], hour: numbers[1],
            minute: numbers[2], second: numbers[3])
    }
}
