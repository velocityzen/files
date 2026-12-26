import FP
import Foundation
import MediaBytes

/// AVI files are RIFF files, with their values in two lists
enum AVI {
    static func tags(in file: ByteSection) -> Result<VideoTags, MediaTagsError> {
        file.form()
            .flatMap { form in form.chunks(.riff) }
            .bind { chunks in chunks.list("hdrl").map { $0 ?? [] } }
            .bind { chunks, _ in chunks.list("INFO").map { $0 ?? [] } }
            .flatMap { _, header, info in
                header.text(of: "IDIT")
                    .bind { _ in info.text(of: "ICRD") }
                    .bind { _, _ in info.text(of: "INAM") }
            }
            .map { recorded, created, title in
                VideoTags(
                    title: title,
                    captured: recorded.flatMap(date) ?? created.flatMap(date))
            }
    }

    /// Cameras write `2009/10/27 12:14:34`, or `Mon Mar 10 15:04:43 2003` as C prints a date
    private static func date(_ text: String) -> CaptureDate? {
        CaptureDate(text) ?? dateOfC(text)
    }

    private static func dateOfC(_ text: String) -> CaptureDate? {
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
