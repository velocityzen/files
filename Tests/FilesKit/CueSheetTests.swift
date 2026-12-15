import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("Cue sheet parsing")
struct CueSheetTests {
    @Test("Reads album metadata, track metadata and indexes")
    func parsesSheet() throws {
        let sheet = try CueSheet.parse(
            """
            REM GENRE "Post Rock"
            REM DATE 2004
            REM DISCNUMBER 1
            REM TOTALDISCS 2
            REM COMMENT "ExactAudioCopy v1.0"
            CATALOG 0000000000000
            PERFORMER "The Band"
            SONGWRITER Someone Else
            TITLE "Album"
            FILE "Album Image.flac" WAVE
              TRACK 01 AUDIO
                TITLE "First"
                ISRC USRC17607839
                INDEX 01 00:00:00
              track 02 audio
                title Second Song
                performer "Guest"
                songwriter "Writer"
                FLAGS DCP
                INDEX 00 03:58:10
                INDEX 01 04:00:00
            """
        ).get()

        #expect(sheet.title == "Album")
        #expect(sheet.performer == "The Band")
        #expect(sheet.songwriter == "Someone Else")
        #expect(sheet.genre == "Post Rock")
        #expect(sheet.date == "2004")
        #expect(sheet.discNumber == "1")
        #expect(sheet.totalDiscs == "2")
        #expect(sheet.files == ["Album Image.flac"])
        #expect(sheet.tracks.count == 2)

        let first = sheet.tracks[0]
        #expect(first.number == 1)
        #expect(first.title == "First")
        #expect(first.isrc == "USRC17607839")
        #expect(first.start == CueSheet.Position(file: 0, time: CueTime(frames: 0)))

        let second = sheet.tracks[1]
        #expect(second.title == "Second Song")
        #expect(second.performer == "Guest")
        #expect(second.songwriter == "Writer")
        #expect(second.indexes[0]?.time == CueTime("03:58:10"))
        #expect(second.start?.time == CueTime(frames: 240 * 75))
    }

    @Test("Unquoted FILE names keep their spaces and drop the file type")
    func unquotedFileName() throws {
        let sheet = try CueSheet.parse(
            """
            FILE My Album.wav WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
            """
        ).get()
        #expect(sheet.files == ["My Album.wav"])
    }

    @Test("Tracks remember which FILE each index is in")
    func multipleFiles() throws {
        let sheet = try CueSheet.parse(
            """
            FILE "01.wav" WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                INDEX 00 04:10:00
            FILE "02.wav" WAVE
                TITLE "Two"
                INDEX 01 00:00:00
            """
        ).get()

        #expect(sheet.files == ["01.wav", "02.wav"])
        #expect(sheet.tracks[1].indexes[0]?.file == 0)
        #expect(sheet.tracks[1].start?.file == 1)
        // Metadata after a FILE line still belongs to the open track
        #expect(sheet.tracks[1].title == "Two")
    }

    @Test("Rejects lines that make no sense where they are")
    func errors() {
        #expect(throws: CueSheetError.trackOutsideFile(line: 1)) {
            try CueSheet.parse("TRACK 01 AUDIO").get()
        }
        #expect(throws: CueSheetError.indexOutsideTrack(line: 2)) {
            try CueSheet.parse("FILE \"a.wav\" WAVE\nINDEX 01 00:00:00").get()
        }
        #expect(throws: CueSheetError.invalidTime(line: 3, "01 00:61:00")) {
            try CueSheet.parse("FILE \"a.wav\" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:61:00").get()
        }
        #expect(throws: CueSheetError.invalidTrackNumber(line: 2, "X")) {
            try CueSheet.parse("FILE \"a.wav\" WAVE\nTRACK X AUDIO").get()
        }
    }

    @Test("CueTime parses mm:ss:ff and converts to sample offsets")
    func cueTime() {
        #expect(CueTime("00:00:00")?.frames == 0)
        #expect(CueTime("01:02:03")?.frames == (62 * 75) + 3)
        #expect(CueTime("120:00:00")?.frames == 120 * 60 * 75)
        #expect(CueTime("00:00:75") == nil)
        #expect(CueTime("00:60:00") == nil)
        #expect(CueTime("00:00") == nil)
        #expect(CueTime("01:02:03")?.description == "01:02:03")

        let oneFrame = CueTime(frames: 1)
        #expect(oneFrame.samples(atSampleRate: 44_100) == 588)
        #expect(oneFrame.samples(atSampleRate: 48_000) == 640)
        #expect(CueTime(frames: 75).samples(atSampleRate: 96_000) == 96_000)
    }

    // MARK: - Loading

    // Detecting an encoding is macOS only, like the detection itself
    #if canImport(Darwin)
    @Test(
        "Detects legacy code pages",
        arguments: [
            (String.Encoding.windowsCP1251, "Группа крови"),
            (String.Encoding.windowsCP1252, "Für Elise – Ça va"),
            (String.Encoding.shiftJIS, "東京の夜"),
        ])
    func detectsEncoding(encoding: String.Encoding, title: String) throws {
        let path = try writeCue(
            "PERFORMER \"\(title)\"\nTITLE \"\(title)\"\nFILE \"a.flac\" WAVE\n  TRACK 01 AUDIO\n    TITLE \"\(title)\"\n    INDEX 01 00:00:00\n",
            encoding: encoding)
        defer { try? FileManager.default.removeItem(atPath: path) }

        let (sheet, used) = try CueSheet.load(from: path).get()
        #expect(used == encoding)
        #expect(sheet.title == title)
        #expect(sheet.tracks.first?.title == title)
    }
    #endif

    @Test("Reads UTF-8 with a byte order mark, and uses an explicit encoding when given")
    func utf8AndExplicit() throws {
        let utf8 = try writeCue(
            "\u{FEFF}TITLE \"Ünïcode\"\nFILE \"a.flac\" WAVE\n  TRACK 01 AUDIO\n    INDEX 01 00:00:00\n",
            encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: utf8) }

        let (sheet, used) = try CueSheet.load(from: utf8).get()
        #expect(used == .utf8)
        #expect(sheet.title == "Ünïcode")

        // Latin-1 decodes any bytes, so the explicit choice must win over detection
        let (latin1, forced) = try CueSheet.load(from: utf8, encoding: .isoLatin1).get()
        #expect(forced == .isoLatin1)
        #expect(latin1.title != "Ünïcode")
    }

    @Test("A missing cue sheet is unreadable")
    func missingFile() {
        #expect(throws: CueSheetError.unreadable("/nonexistent/a.cue")) {
            try CueSheet.load(from: "/nonexistent/a.cue").get()
        }
    }

    private func writeCue(_ text: String, encoding: String.Encoding) throws -> String {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).cue").path(percentEncoded: false)
        try #require(text.data(using: encoding)).write(to: URL(fileURLWithPath: path))
        return path
    }
}

// MARK: - Properties

/// `CueTime` against the "mm:ss:ff" format it parses and prints: 75 frames a second, minutes
/// past 99 for long files, and nothing else accepted.
@Suite("Cue time properties", .hegel)
struct CueTimeProperties {
    /// Minutes around the field's limits: none, one, two digits, three digits, and so many
    /// that the frame count no longer fits in an `Int`
    static let minutes: Gen<Int> = .oneOf(
        .int(in: 0...99),
        .element(of: [0, 59, 60, 99, 100, 999, Int.max / 4_500, Int.max / 4_500 + 1, Int.max]),
        .int(in: 0...Int.max)
    )

    /// Each field with as many leading zeros as drawn
    static func padded(_ value: Int, _ zeros: Int) -> String {
        String(repeating: "0", count: zeros) + String(value)
    }

    /// The time "mm:ss:ff" names is that many frames, or none when it can't be counted.
    @Test(.hegel(testCases: 1_000))
    func parsingCountsFrames() throws {
        // So many minutes once overflowed the frame count, which crashed
        try property(
            examples: [
                ["minutes": 999_999_999_999_999_999, "seconds": 0, "frames": 0, "zeros": [0, 0, 0]]
            ],
            reaching: ["too long to count", "parsed"]
        ) { tc in
            let minutes = try tc.draw(Self.minutes, named: "minutes")
            let seconds = try tc.draw(.int(in: 0...59), named: "seconds")
            let frames = try tc.draw(.int(in: 0...74), named: "frames")
            let zeros = try tc.draw(.array(of: .int(in: 0...2), count: 3...3), named: "zeros")
            let text = [minutes, seconds, frames].enumerated()
                .map { Self.padded($1, zeros[$0]) }.joined(separator: ":")

            let (minuteFrames, overflow) = minutes.multipliedReportingOverflow(by: 4_500)
            let (expected, totalOverflow) = minuteFrames.addingReportingOverflow(seconds * 75 + frames)
            if overflow || totalOverflow {
                #expect(CueTime(text) == nil)
                try tc.event("too long to count")
            } else {
                #expect(CueTime(text)?.frames == expected)
                try tc.event("parsed")
            }
        }
    }

    /// A time prints as "mm:ss:ff" and parses back to the same time.
    @Test(.hegel(testCases: 1_000))
    func printingRoundTrips() throws {
        // Minutes past 32 bits once printed as a negative number
        try property(examples: [["frames": 9_663_676_416_000]]) { tc in
            let frames = try tc.draw(
                .oneOf(.int(in: 0...(100 * 4_500)), .int(in: 0...Int.max)), named: "frames")
            let time = CueTime(frames: frames)
            #expect(CueTime(time.description) == time, "\(time.description)")
        }
    }

    /// Text that is not three fields of digits, seconds under 60 and frames under 75, is not
    /// a time: a field missing or empty, one too many, out of range, or not a number.
    @Test(.hegel(testCases: 1_000))
    func malformedTimesAreRejected() throws {
        try property(
            examples: [
                // An empty field was once skipped, which read "1::59:74" as 1:59:74
                ["fields": ["1", "", "59"], "bad": "74", "position": 3],
                // `Int` takes a sign, so "+1:00:00" was a time
                ["fields": ["00", "00"], "bad": "+1", "position": 0],
            ]
        ) { tc in
            let fields = try tc.draw(
                .array(of: .oneOf(.element(of: ["00", "1", "59", "74"]), .just("")), count: 1...5),
                named: "fields")
            let bad = try tc.draw(
                .oneOf(
                    .just(""), .element(of: ["60", "75", "-1", "1.5", "a", " 1", "1 ", "+1", "-0", "+0", "٣"]),
                    .string(of: .characters("0123456789:x+-"), count: 0...4)),
                named: "bad")
            let position = try tc.draw(.int(in: 0...4), named: "position")
            var parts = fields
            parts.insert(bad, at: min(position, parts.count))
            let text = parts.joined(separator: ":")

            let fieldsInText = text.split(separator: ":", omittingEmptySubsequences: false)
            let isTime =
                fieldsInText.count == 3
                && fieldsInText.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
                && Int(fieldsInText[1]).map { $0 < 60 } == true
                && Int(fieldsInText[2]).map { $0 < 75 } == true
            if !isTime {
                #expect(CueTime(text) == nil, "\(text.debugDescription)")
            }
        }
    }

    /// A whole number of seconds is that many seconds of samples at any whole sample rate.
    @Test(.hegel(testCases: 1_000))
    func wholeSecondsAreWholeSecondsOfSamples() throws {
        try property { tc in
            let seconds = try tc.draw(.int(in: 0...10_000_000), named: "seconds")
            let rate = try tc.draw(
                .oneOf(
                    .element(of: [44_100, 48_000, 88_200, 96_000, 192_000, 8_000, 32_000, 22_050]),
                    .int(in: 1...1_000_000)),
                named: "rate")
            let time = CueTime(frames: seconds * 75)
            #expect(time.samples(atSampleRate: Double(rate)) == Int64(seconds) * Int64(rate))
        }
    }

    /// A later time is never an earlier sample, however long: a time too long to count in
    /// samples is past the end of any file rather than a crash.
    @Test(.hegel(testCases: 1_000))
    func samplesNeverGoBackwards() throws {
        // The longest time once overflowed while counting its samples, which crashed
        try property(
            examples: [["earlier": 0, "later": Int.max, "rate": 44_100]],
            reaching: ["too long to count"]
        ) { tc in
            let earlier = try tc.draw(.oneOf(.int(in: 0...1_000_000), .int(in: 0...Int.max)), named: "earlier")
            let later = try tc.draw(.int(in: earlier...Int.max), named: "later")
            let rate = Double(try tc.draw(.element(of: [44_100, 48_000, 96_000, 192_000]), named: "rate"))
            let laterSamples = CueTime(frames: later).samples(atSampleRate: rate)
            #expect(CueTime(frames: earlier).samples(atSampleRate: rate) <= laterSamples)
            if laterSamples == .max {
                try tc.event("too long to count")
            }
        }
    }

    /// At a rate that does not round to a positive whole number of samples a second, every
    /// time is past the end of any file, rather than a crash or a count that runs backwards.
    @Test(.hegel(testCases: 500))
    func unusableRatesArePastTheEnd() throws {
        // NaN once crashed converting the rate to a whole number
        try property(examples: [["frames": 0, "rate": Double.nan]]) { tc in
            let frames = try tc.draw(.oneOf(.int(in: 0...1_000_000), .int(in: 0...Int.max)), named: "frames")
            let rate = try tc.draw(
                .oneOf(
                    .element(of: [Double.nan, .infinity, -.infinity, 0, 0.4, -1, -44_100, 1e19, -1e19]),
                    .double(in: -1e6...0.49)),
                named: "rate")
            #expect(CueTime(frames: frames).samples(atSampleRate: rate) == .max)
        }
    }
}

/// `CueSheet.parse` on sheets rendered from a model, spelled every way the format allows:
/// keywords in any case, any indentation, LF, CRLF or CR line endings, a byte order mark,
/// blank lines, quoted and bare values, and lines the parser skips.
@Suite("Cue sheet parsing properties", .hegel)
struct CueSheetParsingProperties {
    struct TrackModel: Sendable {
        var number: Int
        var title: String?
        var performer: String?
        var songwriter: String?
        var isrc: String?
        var indexes: [Index]
    }

    struct Index: Sendable {
        var number: Int
        var time: CueTime
    }

    struct FileModel: Sendable {
        var name: String
        var tracks: [TrackModel]
    }

    struct SheetModel: Sendable {
        var title: String?
        var performer: String?
        var songwriter: String?
        var genre: String?
        var date: String?
        var discNumber: String?
        var totalDiscs: String?
        var files: [FileModel]

        /// The sheet the parser should build
        var expected: CueSheet {
            var sheet = CueSheet()
            sheet.title = title
            sheet.performer = performer
            sheet.songwriter = songwriter
            sheet.genre = genre
            sheet.date = date
            sheet.discNumber = discNumber
            sheet.totalDiscs = totalDiscs
            sheet.files = files.map(\.name)
            for (fileIndex, file) in files.enumerated() {
                for model in file.tracks {
                    var track = CueSheet.Track(number: model.number)
                    track.title = model.title
                    track.performer = model.performer
                    track.songwriter = model.songwriter
                    track.isrc = model.isrc
                    for index in model.indexes {
                        track.indexes[index.number] = CueSheet.Position(file: fileIndex, time: index.time)
                    }
                    sheet.tracks.append(track)
                }
            }
            return sheet
        }
    }

    /// Values hold no quotes, CRs or LFs, which a cue sheet can't express; other line
    /// separators, such as U+0085 and U+2028, are text. Nor do they start
    /// with a scalar that joins the character before it, such as a combining accent, or end
    /// with one that joins the character after it: the parser reads `Character`s, so such a
    /// value and its quote or space would be one character.
    static let value: Gen<String> = Gen.oneOf(
        Gen.string(of: .characters("ab -"), count: 0...6),
        Gen.string(of: .characters("ab \u{85}\u{2028}\u{0B}\u{0C}"), count: 0...6),
        Gen.string(count: 0...16)
    )
    .map { $0.filter { $0 != "\"" && !$0.unicodeScalars.contains { $0 == "\n" || $0 == "\r" } } }
    .filter { "\"\($0)\"".count == $0.count + 2 && " \($0) ".count == $0.count + 2 }

    static let time: Gen<CueTime> = .oneOf(
        Gen.int(in: 0...(80 * 4_500)).map(CueTime.init(frames:)),
        Gen.int(in: 0...(10_000 * 4_500)).map(CueTime.init(frames:))
    )

    static let track: Gen<TrackModel> = Hegel.zip(
        Gen.oneOf(Gen.int(in: 1...99), Gen.int(in: 0...10_000)),
        Gen.optional(value), Gen.optional(value), Gen.optional(value),
        Gen.optional(Gen.string(of: .characters("ABCZ0129"), count: 12...12)),
        Gen.array(
            of: Hegel.zip(Gen.oneOf(Gen.int(in: 0...2), Gen.int(in: 0...99)), time).map(Index.init),
            count: 0...3)
    )
    .map(TrackModel.init)

    static let sheet: Gen<SheetModel> = Hegel.zip(
        Gen.optional(value), Gen.optional(value), Gen.optional(value), Gen.optional(value),
        Gen.optional(value), Gen.optional(value), Gen.optional(value),
        Gen.array(
            of: Hegel.zip(
                value.filter { !$0.isEmpty },
                Gen.array(of: track, count: 0...4)
            )
            .map(FileModel.init),
            count: 0...3)
    )
    .map(SheetModel.init)

    /// How one sheet is spelled
    struct Spelling: Sendable {
        var lineEnding: String
        var byteOrderMark: Bool
        var trailingLineEnding: Bool
        /// Case of each keyword: as is, lowercased, or capitalized
        var keywordCase: [Int]
        var indentation: [String]
        /// Whether each value is written bare when it can be
        var bare: [Bool]
        /// Lines the parser skips, and where they go
        var skipped: [(line: String, position: Int)]
    }

    static let spelling: Gen<Spelling> = Hegel.zip(
        Gen.element(of: ["\n", "\r\n", "\r"]),
        Gen.bool(), Gen.bool(),
        Gen.array(of: Gen.int(in: 0...2), count: 1...8),
        Gen.array(of: Gen.element(of: ["", "  ", "    ", "\t"]), count: 1...8),
        Gen.array(of: Gen.bool(), count: 1...8),
        Gen.array(
            of: Hegel.zip(
                Gen.element(of: [
                    "", "   ", "CATALOG 0000000000000", "FLAGS DCP", "PREGAP 00:02:00",
                    "POSTGAP 99:99:99", "CDTEXTFILE \"a.cdt\"", "REM COMMENT \"EAC\"",
                    "REM", "SOMETHING else", "rem replaygain_album_gain -1.0 dB",
                ]),
                Gen.int(in: 0...1_000)),
            count: 0...4)
    )
    .map { Spelling(lineEnding: $0, byteOrderMark: $1, trailingLineEnding: $2, keywordCase: $3, indentation: $4, bare: $5, skipped: $6.map { (line: $0, position: $1) }) }

    /// Renders the sheet as lines, spelled as drawn
    static func lines(_ sheet: SheetModel, _ spelling: Spelling) -> [String] {
        var count = 0
        func next<T>(_ choices: [T]) -> T {
            defer { count += 1 }
            return choices[count % choices.count]
        }
        func keyword(_ word: String) -> String {
            switch next(spelling.keywordCase) {
                case 1: word.lowercased()
                case 2: word.prefix(1) + word.dropFirst().lowercased()
                default: word
            }
        }
        func quoted(_ value: String) -> String {
            let canBeBare = !value.isEmpty && value.first?.isWhitespace == false
                && value.last?.isWhitespace == false && value.first != "\u{FEFF}"
                && value.last != "\u{FEFF}"
            return canBeBare && next(spelling.bare) ? value : "\"\(value)\""
        }
        func line(_ text: String) -> String {
            next(spelling.indentation) + text
        }

        var lines: [String] = []
        let remarks: [(String, String?)] = [
            ("GENRE", sheet.genre), ("DATE", sheet.date), ("DISCNUMBER", sheet.discNumber),
            ("TOTALDISCS", sheet.totalDiscs),
        ]
        for (field, value) in remarks {
            if let value {
                lines.append(line("\(keyword("REM")) \(keyword(field)) \(quoted(value))"))
            }
        }
        let album: [(String, String?)] = [
            ("PERFORMER", sheet.performer), ("SONGWRITER", sheet.songwriter), ("TITLE", sheet.title),
        ]
        for (field, value) in album {
            if let value {
                lines.append(line("\(keyword(field)) \(quoted(value))"))
            }
        }
        for file in sheet.files {
            lines.append(line("\(keyword("FILE")) \(quoted(file.name)) \(keyword("WAVE"))"))
            for track in file.tracks {
                let number = next([String(track.number), String(format: "%02d", track.number)])
                lines.append(line("\(keyword("TRACK")) \(number) \(keyword("AUDIO"))"))
                let fields: [(String, String?)] = [
                    ("TITLE", track.title), ("PERFORMER", track.performer),
                    ("SONGWRITER", track.songwriter), ("ISRC", track.isrc),
                ]
                for (field, value) in fields {
                    if let value {
                        lines.append(line("\(keyword(field)) \(quoted(value))"))
                    }
                }
                for index in track.indexes {
                    lines.append(
                        line("\(keyword("INDEX")) \(String(format: "%02d", index.number)) \(index.time)"))
                }
            }
        }
        for skipped in spelling.skipped {
            lines.insert(line(skipped.line), at: skipped.position % (lines.count + 1))
        }
        return lines
    }

    static func text(_ lines: [String], _ spelling: Spelling) -> String {
        (spelling.byteOrderMark ? "\u{FEFF}" : "") + lines.joined(separator: spelling.lineEnding)
            + (spelling.trailingLineEnding ? spelling.lineEnding : "")
    }

    /// A sheet parses to the files, tracks, indexes and metadata it was written with, however
    /// it is spelled.
    @Test(.hegel(testCases: 1_000))
    func renderedSheetsParseBack() throws {
        try property(
            examples: [
                // U+0085 inside a title once ended the line there
                [
                    "sheet": SheetModel(
                        title: "a\u{85}b", performer: nil, songwriter: nil, genre: nil, date: nil,
                        discNumber: nil, totalDiscs: nil, files: []),
                    "spelling": Spelling(
                        lineEnding: "\n", byteOrderMark: false, trailingLineEnding: false, keywordCase: [0],
                        indentation: [""], bare: [false], skipped: []),
                ]
            ],
            reaching: ["several files", "a track with indexes", "a bare value", "a line separator in a value"]
        ) { tc in
            let sheet = try tc.draw(Self.sheet, named: "sheet")
            let spelling = try tc.draw(Self.spelling, named: "spelling")
            let text = Self.text(Self.lines(sheet, spelling), spelling)

            #expect(CueSheet.parse(text) == .success(sheet.expected), "\(text.debugDescription)")

            if sheet.files.count > 1 { try tc.event("several files") }
            if sheet.files.contains(where: { $0.tracks.contains { !$0.indexes.isEmpty } }) {
                try tc.event("a track with indexes")
            }
            if spelling.bare.contains(true) { try tc.event("a bare value") }
            if text.unicodeScalars.contains(where: { ["\u{85}", "\u{2028}", "\u{0B}", "\u{0C}"].contains($0) }) {
                try tc.event("a line separator in a value")
            }
        }
    }

    /// A sheet saved in an encoding loads as its text parses. Told the encoding, load uses it
    /// and reports it. Not told, load reads UTF-8 as UTF-8, and otherwise either reports an
    /// encoding whose text parses to the sheet it returns, or that it found none.
    @Test(.hegel(testCases: 300))
    func loadedSheetsMatchTheirText() throws {
        try property(reaching: ["legacy encoding", "told the encoding", "detected an encoding"]) { tc in
            let sheet = try tc.draw(Self.sheet, named: "sheet")
            let spelling = try tc.draw(Self.spelling, named: "spelling")
            let wanted = try tc.draw(
                .element(of: [String.Encoding.utf8, .utf16, .isoLatin1, .windowsCP1251, .windowsCP1252]),
                named: "encoding")
            let told = try tc.draw(.bool(), named: "told")
            let text = Self.text(Self.lines(sheet, spelling), spelling)
            // Text the encoding can't hold is saved as UTF-8
            let (data, encoding) =
                text.data(using: wanted, allowLossyConversion: false).map { ($0, wanted) } ?? (Data(text.utf8), .utf8)
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("sheet-\(UUID().uuidString).cue").path(percentEncoded: false)
            try data.write(to: URL(fileURLWithPath: path))
            defer { try? FileManager.default.removeItem(atPath: path) }
            tc.note("saved as \(encoding)")

            let loaded = CueSheet.load(from: path, encoding: told ? encoding : nil)

            if told || encoding == .utf8 {
                let result = loaded.map { "\($0.encoding)" }
                #expect(result == .success("\(encoding)"))
                #expect(loaded.map(\.sheet) == .success(sheet.expected))
            } else {
                switch loaded {
                    case .success(let (loadedSheet, detected)):
                        let decoded = String(data: data, encoding: detected)
                        #expect(decoded.map(CueSheet.parse) == .success(loadedSheet))
                        try tc.event("detected an encoding")
                    case .failure(let error):
                        #expect(error == .unknownEncoding(path))
                }
            }
            if encoding != .utf8 { try tc.event("legacy encoding") }
            if told { try tc.event("told the encoding") }
        }
    }

    /// A line that doesn't belong is reported with its own line number, counting blank lines,
    /// whatever line endings the sheet uses: a bad track number or time anywhere, a TRACK
    /// before any FILE, an INDEX before any TRACK.
    @Test(.hegel(testCases: 1_000))
    func errorsNameTheirLine() throws {
        try property(reaching: ["bad number", "bad time", "track outside a file", "index outside a track"]) { tc in
            let sheet = try tc.draw(Self.sheet, named: "sheet")
            let spelling = try tc.draw(Self.spelling, named: "spelling")
            var lines = Self.lines(sheet, spelling)
            let kind = try tc.draw(.int(in: 0...3), named: "kind")

            let firstFile = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).uppercased().hasPrefix("FILE") } ?? lines.count
            let firstTrack = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).uppercased().hasPrefix("TRACK") } ?? lines.count
            let expected: CueSheetError
            switch kind {
                case 0:
                    let position = try tc.draw(.int(in: 0...lines.count), named: "position")
                    lines.insert("TRACK X1 AUDIO", at: position)
                    expected = .invalidTrackNumber(line: position + 1, "X1")
                    try tc.event("bad number")
                case 1:
                    let position = try tc.draw(.int(in: 0...lines.count), named: "position")
                    let time = try tc.draw(.element(of: ["1:60:00", "00:00:75", "00::00", "1:2:3:4", "x"]), named: "time")
                    lines.insert("  INDEX 01 \(time)", at: position)
                    expected = .invalidTime(line: position + 1, "01 \(time)")
                    try tc.event("bad time")
                case 2:
                    let position = try tc.draw(.int(in: 0...firstFile), named: "position")
                    lines.insert("TRACK 01 AUDIO", at: position)
                    expected = .trackOutsideFile(line: position + 1)
                    try tc.event("track outside a file")
                default:
                    let position = try tc.draw(.int(in: 0...min(firstFile, firstTrack)), named: "position")
                    lines.insert("INDEX 01 00:00:00", at: position)
                    expected = .indexOutsideTrack(line: position + 1)
                    try tc.event("index outside a track")
            }

            let text = Self.text(lines, spelling)
            #expect(CueSheet.parse(text) == .failure(expected), "\(text.debugDescription)")
        }
    }
}
