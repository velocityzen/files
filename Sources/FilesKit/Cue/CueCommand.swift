import FP
import Foundation

/// A command in a cue sheet that this library uses.
enum CueCommand: Equatable {
    case file(String)
    case track(Int)
    case index(Int, CueTime)
    case title(String)
    case performer(String)
    case songwriter(String)
    case isrc(String)
    case genre(String)
    case date(String)
    case discNumber(String)
    case totalDiscs(String)
}

/// A command and the number of its line, for error messages.
struct CueLine: Equatable {
    let number: Int
    let command: CueCommand
}

extension CueLine {
    /// Parses one line of a cue sheet.
    ///
    /// The parser compares Unicode scalars, not characters. In Swift, a quote or a space can
    /// combine with an accent after it, or with some letters before it, to one `Character`. The
    /// parser must still find the quote or the space.
    ///
    /// - Parameters:
    ///   - line: The text of the line.
    ///   - number: The number of the line, counted from 1.
    /// - Returns: The command, or `nil` for a line that this library ignores. These are `CATALOG`,
    ///   `FLAGS`, `PREGAP`, `POSTGAP`, `CDTEXTFILE`, most `REM` fields, and unknown commands.
    static func parse(_ line: Substring, number: Int) -> Result<CueLine?, CueSheetError> {
        let (keyword, rest) = splitWord(line)
        return command(keyword.uppercased(), rest, line: number)
            .map { $0.map { CueLine(number: number, command: $0) } }
    }

    /// Parses the rest of a line after its keyword.
    private static func command(
        _ keyword: String,
        _ rest: Substring,
        line: Int
    ) -> Result<CueCommand?, CueSheetError> {
        switch keyword {
            case "FILE": .success(.file(fileName(rest)))
            case "TRACK": trackNumber(rest, line: line).map { .track($0) }
            case "INDEX": index(rest, line: line).map { $0 }
            case "TITLE": .success(.title(value(rest)))
            case "PERFORMER": .success(.performer(value(rest)))
            case "SONGWRITER": .success(.songwriter(value(rest)))
            case "ISRC": .success(.isrc(value(rest)))
            case "REM": .success(remark(rest))
            default: .success(nil)
        }
    }

    /// Parses the number of a `TRACK` line. An error contains the text as it is in the line.
    private static func trackNumber(_ rest: Substring, line: Int) -> Result<Int, CueSheetError> {
        let text = splitWord(rest).word
        return .fromOptional(number(text), error: .invalidTrackNumber(line: line, String(text)))
    }

    /// Parses the number and the time of an `INDEX` line, such as `01 03:25:40`.
    private static func index(_ rest: Substring, line: Int) -> Result<CueCommand, CueSheetError> {
        let (numberText, timeText) = splitWord(rest)
        guard let number = number(numberText), let time = CueTime(timeText) else {
            return .failure(.invalidTime(line: line, String(rest)))
        }
        return .success(.index(number, time))
    }

    /// Parses a number that has only the digits from 0 to 9. `Int` also accepts a sign.
    private static func number(_ text: Substring) -> Int? {
        guard !text.isEmpty, text.unicodeScalars.allSatisfy(\.isASCIIDigit) else {
            return nil
        }
        return Int(text)
    }

    /// Parses the `REM` fields that become tags.
    private static func remark(_ rest: Substring) -> CueCommand? {
        let (field, text) = splitWord(rest)
        return switch field.uppercased() {
            case "GENRE": .genre(value(text))
            case "DATE": .date(value(text))
            case "DISCNUMBER": .discNumber(value(text))
            case "TOTALDISCS": .totalDiscs(value(text))
            default: nil
        }
    }

    /// Splits a line into its first word and the rest.
    private static func splitWord(_ line: Substring) -> (word: Substring, rest: Substring) {
        let scalars = line.unicodeScalars
        let start = scalars.firstIndex { !$0.properties.isWhitespace } ?? scalars.endIndex
        let end = scalars[start...].firstIndex { $0.properties.isWhitespace } ?? scalars.endIndex
        let rest = scalars[end...].firstIndex { !$0.properties.isWhitespace } ?? scalars.endIndex
        return (Substring(scalars[start..<end]), Substring(scalars[rest...]))
    }

    /// Returns a value without its quotes. A value without quotes continues to the end of the line.
    ///
    /// The last quote of the line ends the value, because the value itself can contain quotes, such
    /// as `"The "Best" Song"`.
    private static func value(_ text: Substring) -> String {
        let scalars = text.trimmingWhitespace().unicodeScalars
        guard scalars.first == "\"", let close = scalars.dropFirst().lastIndex(of: "\"") else {
            return String(Substring(scalars))
        }
        return String(Substring(scalars[scalars.index(after: scalars.startIndex)..<close]))
    }

    /// Returns the file name of a `FILE` line, without the type after it, such as `WAVE`.
    private static func fileName(_ text: Substring) -> String {
        let text = text.trimmingWhitespace()
        let scalars = text.unicodeScalars
        if scalars.first == "\"" {
            return value(text)
        }
        guard let space = scalars.lastIndex(where: \.properties.isWhitespace) else {
            return String(text)
        }
        return String(Substring(scalars[..<space]).trimmingWhitespace())
    }
}
