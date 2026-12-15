import FP
import Foundation

extension CueSheet {
    /// A cue sheet and the text encoding it was read with
    public typealias Loaded = (sheet: CueSheet, encoding: String.Encoding)

    /// Reads and parses a cue sheet file
    /// - Parameter encoding: Text encoding to use; when nil, UTF-8 is tried first, then the
    ///   encoding is detected (macOS only), since many cue sheets use legacy code pages
    public static func load(
        from path: String,
        encoding: String.Encoding? = nil
    ) -> Result<Loaded, CueSheetError> {
        readCueFile(at: path)
            .flatMap { decode($0, encoding: encoding, path: path) }
            .bind { decoded in parse(decoded.text) }
            .map { decoded, sheet in (sheet, decoded.encoding) }
    }

    private static func readCueFile(at path: String) -> Result<Data, CueSheetError> {
        fileContents(at: path).mapError { _ in .unreadable(path) }
    }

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

/// Text decoded from bytes, with the encoding that decoded it
private struct DecodedText {
    let text: String
    let encoding: String.Encoding

    init?(_ data: Data, encoding: String.Encoding) {
        guard let text = String(data: data, encoding: encoding) else {
            return nil
        }
        self.text = text
        self.encoding = encoding
    }

    /// The code pages most cue sheets that are not UTF-8 use, suggested to the detector
    private static let likelyEncodings: [String.Encoding] = [
        .windowsCP1251, .shiftJIS, .windowsCP1252,
    ]

    /// Detects legacy code pages such as Windows-1251 or Shift JIS (macOS only). A short text
    /// fits many code pages, so the detector runs twice: on its own, and with the code pages
    /// most cue sheets use suggested. On its own it often reads a short Latin or Japanese
    /// title, such as "Ñandú" or "花束を君に", as Arabic, Thai or Turkish. With the
    /// suggestions it pulls Polish, Greek, Arabic, Hebrew or Thai text into one of them. The
    /// reading whose words each stay in one script wins, the detector's own on a tie.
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

/// The writing systems a cue sheet's words are in, as far as telling code pages apart needs
private enum Script {
    case latin, greek, cyrillic, hebrew, arabic, thai
    /// Chinese, Japanese and Korean, whose words mix ideographs with kana or hangul
    case cjk
    case other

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
    /// How much a decoded text reads like real text: each scalar beyond ASCII that is in a
    /// word whose letters are all in one script counts one up, and each other one, such as a
    /// symbol or a letter in a word that mixes scripts, counts one down. A text read with the
    /// wrong code page mixes scripts in a word, as "رandú" for "Ñandú", or turns letters
    /// into symbols, as "Za¿ó³æ" for "Zażółć".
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
