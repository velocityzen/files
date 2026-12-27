import FP
import Foundation

extension CueSheet {
    /// A cue sheet and the text encoding of its file.
    public typealias Loaded = (sheet: CueSheet, encoding: String.Encoding)

    /// Reads and parses a cue sheet file.
    ///
    /// Many cue sheets do not use UTF-8. If you do not give an encoding, this function tries UTF-8
    /// first. If that fails, it detects the encoding from the text. The detection works only on
    /// Apple platforms.
    ///
    /// ```swift
    /// switch CueSheet.load(from: "Album.cue") {
    ///     case .success(let loaded): print("\(loaded.sheet.tracks.count) tracks")
    ///     case .failure(let error): print(error.localizedDescription)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - path: The path of the cue sheet.
    ///   - encoding: The encoding of the text, or `nil` to detect it.
    /// - Returns: The cue sheet and its encoding, or an error with the line that is not valid.
    public static func load(
        from path: String,
        encoding: String.Encoding? = nil
    ) -> Result<Loaded, CueSheetError> {
        readCueFile(at: path)
            .flatMap { decode($0, encoding: encoding, path: path) }
            .bind { decoded in parse(decoded.text) }
            .map { decoded, sheet in (sheet, decoded.encoding) }
    }

    /// The maximum size of a cue sheet file, in bytes. A cue sheet with 99 tracks has about 10 KB.
    static let maximumSize = 1024 * 1024

    /// Reads the bytes of a cue sheet file.
    ///
    /// This stops after ``maximumSize``. The user can give an audio file by mistake, and it takes
    /// a long time to detect the encoding of so many bytes.
    private static func readCueFile(at path: String) -> Result<Data, CueSheetError> {
        let withFile = openForReading(path)
        return withFile { file in file.readData(count: maximumSize + 1) }
            .mapError { _ in .unreadable(path) }
            .flatMap { data in
                data.count <= maximumSize ? .success(data) : .failure(.tooLarge(path))
            }
    }

    /// Decodes the text of a cue sheet, and detects its encoding if none is given.
    private static func decode(
        _ data: Data,
        encoding: String.Encoding?,
        path: String
    ) -> Result<DecodedText, CueSheetError> {
        let decoded =
            if let encoding {
                DecodedText(data, encoding: encoding)
            } else {
                DecodedText(data, encoding: .utf8) ?? DecodedText(detecting: data)
            }
        return .fromOptional(decoded, error: .unknownEncoding(path))
    }
}

/// A text and the encoding of its bytes.
private struct DecodedText {
    let text: String
    let encoding: String.Encoding

    /// Decodes bytes in a known encoding. The result is `nil` if they are not valid in it.
    init?(_ data: Data, encoding: String.Encoding) {
        guard let text = String(data: data, encoding: encoding) else {
            return nil
        }
        self.text = text
        self.encoding = encoding
    }

    /// The most common encodings of cue sheets that are not in UTF-8.
    private static let likelyEncodings: [String.Encoding] = [
        .windowsCP1251, .shiftJIS, .windowsCP1252,
    ]

    /// Decodes bytes and detects their encoding, such as Windows-1251 or Shift JIS.
    ///
    /// A short text is valid in many encodings, so the detector of Foundation runs twice:
    ///
    /// - Without suggestions, it often reads a short Latin or Japanese title, such as "Ñandú" or
    ///   "花束を君に", as Arabic, Thai or Turkish.
    /// - With the most common encodings as suggestions, it often reads Polish, Greek, Arabic,
    ///   Hebrew or Thai text in one of those encodings.
    ///
    /// This uses the text that looks more like real words. If both look the same, it uses the text
    /// from the run without suggestions. The result is always `nil` on platforms other than those
    /// of Apple.
    init?(detecting data: Data) {
        #if canImport(Darwin)
        let alone = Self.detect(data, suggesting: [])
        let suggested = Self.detect(data, suggesting: Self.likelyEncodings)
        let chosen =
            if let suggested,
                alone.map({ suggested.text.plausibility > $0.text.plausibility }) ?? true
            {
                suggested
            } else {
                alone
            }
        guard let chosen else {
            return nil
        }
        self = chosen
        #else
        return nil
        #endif
    }

    private init(text: String, encoding: String.Encoding) {
        self.text = text
        self.encoding = encoding
    }

    #if canImport(Darwin)
    /// Runs the detector of Foundation, with or without suggestions.
    private static func detect(_ data: Data, suggesting encodings: [String.Encoding])
        -> DecodedText?
    {
        var options: [StringEncodingDetectionOptionsKey: Any] = [.allowLossyKey: false]
        if !encodings.isEmpty {
            options[.suggestedEncodingsKey] = encodings.map { NSNumber(value: $0.rawValue) }
        }
        var converted: NSString?
        let detected = NSString.stringEncoding(
            for: data, encodingOptions: options, convertedString: &converted,
            usedLossyConversion: nil)
        guard detected != 0, let converted else {
            return nil
        }
        return DecodedText(text: converted as String, encoding: String.Encoding(rawValue: detected))
    }
    #endif
}

/// The writing system of a letter. It helps to find the correct encoding of a text.
private enum Script {
    case latin, greek, cyrillic, hebrew, arabic, thai
    /// Chinese, Japanese and Korean. One word can mix the characters of these scripts.
    case cjk
    case other

    /// Finds the script of a letter.
    init(_ scalar: Unicode.Scalar) {
        self =
            switch scalar.value {
                case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF: .latin
                case 0x370...0x3FF, 0x1F00...0x1FFF: .greek
                case 0x400...0x52F: .cyrillic
                case 0x590...0x5FF: .hebrew
                case 0x600...0x6FF, 0x750...0x77F, 0xFB50...0xFDFF, 0xFE70...0xFEFF: .arabic
                case 0xE00...0xE7F: .thai
                case 0x1100...0x11FF, 0x3040...0x30FF, 0x3130...0x318F, 0x31F0...0x31FF,
                    0x3400...0x4DBF,
                    0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF66...0xFF9F:
                    .cjk
                default: .other
            }
    }
}

extension String {
    /// A score that says how much a decoded text looks like real words.
    ///
    /// Only scalars that are not ASCII count. A scalar adds one point if all letters of its word
    /// are in the same script. Any other scalar, such as a symbol, subtracts one point.
    ///
    /// A text in the wrong encoding gets a low score. It mixes scripts in one word, such as
    /// "رandú" for "Ñandú", or it has symbols in place of letters, such as "Za¿ó³æ" for "Zażółć".
    fileprivate var plausibility: Int {
        var score = 0
        var word: [Unicode.Scalar] = []
        func endWord() {
            let scripts = Set(word.filter(\.properties.isAlphabetic).map(Script.init))
            let oneScript = scripts.count == 1 && !scripts.contains(.other)
            score += word.count { !$0.isASCII } * (oneScript ? 1 : -1)
            word = []
        }
        for scalar in unicodeScalars {
            let category = scalar.properties.generalCategory
            if scalar.properties.isAlphabetic || category == .nonspacingMark
                || category == .spacingMark
            {
                word.append(scalar)
            } else {
                endWord()
                if !scalar.isASCII {
                    score -= 1
                }
            }
        }
        endWord()
        return score
    }
}
