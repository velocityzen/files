import FP
import Foundation

/// A cue sheet line that affects the parsed sheet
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

/// A command with the number of the line it came from, for error messages
struct CueLine: Equatable {
    let number: Int
    let command: CueCommand
}

extension CueLine {
    /// The command on a line, or nil for a line that doesn't affect the sheet: CATALOG,
    /// FLAGS, PREGAP, POSTGAP, CDTEXTFILE, other REM fields, and unknown keywords.
    ///
    /// Quotes and whitespace are found a scalar at a time. A cue sheet is a line of bytes, and
    /// a quote or a space followed by a combining accent, or one after a scalar that joins the
    /// next one, such as U+0D4E, is one `Character` but still a quote or a space.
    static func parse(_ line: Substring, number: Int) -> Result<CueLine?, CueSheetError> {
        let (keyword, rest) = splitWord(line)
        return command(keyword.uppercased(), rest, line: number)
            .map { $0.map { CueLine(number: number, command: $0) } }
    }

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

    /// A track number as written, so an error shows the text on the line
    private static func trackNumber(_ rest: Substring, line: Int) -> Result<Int, CueSheetError> {
        let text = splitWord(rest).word
        return .fromOptional(number(text), error: .invalidTrackNumber(line: line, String(text)))
    }

    /// "nn mm:ss:ff"
    private static func index(_ rest: Substring, line: Int) -> Result<CueCommand, CueSheetError> {
        let (numberText, timeText) = splitWord(rest)
        guard let number = number(numberText), let time = CueTime(timeText) else {
            return .failure(.invalidTime(line: line, String(rest)))
        }
        return .success(.index(number, time))
    }

    /// A number of ASCII digits only, like a time's fields; `Int` would also take a sign
    private static func number(_ text: Substring) -> Int? {
        guard !text.isEmpty, text.unicodeScalars.allSatisfy(\.isASCIIDigit) else {
            return nil
        }
        return Int(text)
    }

    /// The REM fields that end up in tags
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

    /// Splits "WORD rest of line" at the first whitespace after the word, as written
    private static func splitWord(_ line: Substring) -> (word: Substring, rest: Substring) {
        let scalars = line.unicodeScalars
        let start = scalars.firstIndex { !$0.properties.isWhitespace } ?? scalars.endIndex
        let end = scalars[start...].firstIndex { $0.properties.isWhitespace } ?? scalars.endIndex
        let rest = scalars[end...].firstIndex { !$0.properties.isWhitespace } ?? scalars.endIndex
        return (Substring(scalars[start..<end]), Substring(scalars[rest...]))
    }

    /// A value that may be quoted; unquoted values run to the end of the line
    private static func value(_ text: Substring) -> String {
        let scalars = text.trimmingWhitespace().unicodeScalars
        guard scalars.first == "\"", let close = scalars.dropFirst().firstIndex(of: "\"") else {
            return String(Substring(scalars))
        }
        return String(Substring(scalars[scalars.index(after: scalars.startIndex)..<close]))
    }

    /// The file name of a FILE line, without its trailing type (WAVE, MP3, ...)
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
