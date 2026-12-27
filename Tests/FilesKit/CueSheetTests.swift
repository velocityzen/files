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

    @Test("The last quote of a line ends a value, so the value can contain quotes")
    func quotesInValues() throws {
        let sheet = try CueSheet.parse(
            """
            TITLE "The "Best" Album"
            FILE "The "Best" Album.wav" WAVE
              TRACK 01 AUDIO
                TITLE "The "Best" Song"
                PERFORMER ""Weird Al" Yankovic"
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                TITLE "No end
                PERFORMER ""
                INDEX 01 01:00:00
            """
        ).get()
        #expect(sheet.title == "The \"Best\" Album")
        #expect(sheet.files == ["The \"Best\" Album.wav"])
        #expect(sheet.tracks[0].title == "The \"Best\" Song")
        #expect(sheet.tracks[0].performer == "\"Weird Al\" Yankovic")
        #expect(sheet.tracks[1].title == "\"No end")
        #expect(sheet.tracks[1].performer == "")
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

    // The detector alone once read the Latin and Japanese titles as another code page, such as
    // Arabic for "Ñandú". With the common code pages suggested, it read the Polish, Greek,
    // Turkish, Arabic, Hebrew and Thai ones as Latin-1 or Cyrillic. A title of one letter,
    // such as "à", fits several code pages equally well, so it is not here, nor are the
    // Hebrew and simplified Chinese ones the detector misreads in a sheet this short.
    @Test(
        "Detects a legacy code page from one short title",
        arguments: [
            (String.Encoding.windowsCP1252, "Ñandú"), (.windowsCP1252, "Ça va"),
            (.windowsCP1252, "Señorita"),
            (.shiftJIS, "花束を君に"), (.shiftJIS, "ヒカル"), (.shiftJIS, "夜"),
            (.windowsCP1251, "Кукушка"), (.windowsCP1251, "Пачка сигарет"),
            (.windowsCP1250, "Łódź"), (.windowsCP1250, "Zażółć gęślą jaźń"),
            (.windowsCP1253, "Ζορμπάς"), (.windowsCP1253, "Μίκης Θεοδωράκης"),
            (.windowsCP1254, "Ağlama"), (.windowsCP1254, "Şımarık"),
            (Self.codePage(.windowsArabic), "فيروز"),
            (Self.codePage(.windowsArabic), "نسم علينا الهوى"),
            (Self.codePage(.dosThai), "รักเธอ"), (Self.codePage(.big5), "周杰倫 葉惠美 以父之名"),
            (Self.codePage(.EUC_KR), "아이유 꽃갈피 나의 옛날이야기"),
        ])
    func detectsEncodingOfAShortTitle(encoding: String.Encoding, title: String) throws {
        let path = try writeCue(
            "PERFORMER \"Band\"\nFILE \"a.wav\" WAVE\n  TRACK 01 AUDIO\n    TITLE \"\(title)\"\n    INDEX 01 00:00:00",
            encoding: encoding)
        defer { try? FileManager.default.removeItem(atPath: path) }

        let (sheet, _) = try CueSheet.load(from: path).get()
        #expect(sheet.tracks.first?.title == title)
    }

    // With the common code pages suggested, the detector once read these sheets as Latin-1 or
    // Cyrillic
    @Test(
        "Detects a legacy code page from a whole sheet",
        arguments: [
            (String.Encoding.windowsCP1250, "Kazik Staszewski", "Zażółć gęślą jaźń", "Łódź"),
            (.windowsCP1253, "Μίκης Θεοδωράκης", "Ζορμπάς", "Ζορμπάς"),
            (.windowsCP1254, "Tarkan", "Şımarık", "Şıkıdım"),
            (Self.codePage(.windowsArabic), "فيروز", "نسم علينا الهوى", "سألوني الناس"),
            (Self.codePage(.windowsHebrew), "עומר אדם", "שיר אהבה", "תל אביב"),
            (Self.codePage(.dosThai), "เบิร์ด ธงไชย", "รักเธอ", "คู่กัด"),
            (Self.codePage(.GB_18030_2000), "周杰伦", "叶惠美", "以父之名"),
            (Self.codePage(.big5), "周杰倫", "葉惠美", "以父之名"),
            (Self.codePage(.EUC_KR), "아이유", "꽃갈피", "나의 옛날이야기"),
            (.windowsCP1251, "Кино", "Группа крови", "Группа крови"),
            (.shiftJIS, "宇多田ヒカル", "First Love", "Automatic"),
        ])
    func detectsEncodingOfASheet(
        encoding: String.Encoding, performer: String, album: String, track: String
    ) throws {
        let path = try writeCue(
            "PERFORMER \"\(performer)\"\nTITLE \"\(album)\"\nFILE \"\(performer) - \(album).flac\" WAVE\n"
                + "  TRACK 01 AUDIO\n    TITLE \"\(track)\"\n    INDEX 01 00:00:00\n",
            encoding: encoding)
        defer { try? FileManager.default.removeItem(atPath: path) }

        let (sheet, used) = try CueSheet.load(from: path).get()
        #expect(sheet.performer == performer)
        #expect(sheet.title == album)
        #expect(sheet.tracks.first?.title == track)
        #expect(
            String(data: try Data(contentsOf: URL(fileURLWithPath: path)), encoding: used) != nil)
    }

    static func codePage(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
        )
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

    @Test("A file that is too large for a cue sheet is refused before its encoding is detected")
    func tooLarge() throws {
        let line = "REM COMMENT \"\(String(repeating: "x", count: 1_000))\"\n"
        let limit = CueSheet.maximumSize
        let text = String(repeating: line, count: limit / line.utf8.count + 1)
        let fits = try writeCue(String(text.prefix(limit)), encoding: .utf8)
        let tooLarge = try writeCue(String(text.prefix(limit + 1)), encoding: .utf8)
        defer {
            try? FileManager.default.removeItem(atPath: fits)
            try? FileManager.default.removeItem(atPath: tooLarge)
        }

        #expect(try CueSheet.load(from: fits).get().sheet.tracks.isEmpty)
        #expect(throws: CueSheetError.tooLarge(tooLarge)) {
            try CueSheet.load(from: tooLarge).get()
        }
    }

    private func writeCue(_ text: String, encoding: String.Encoding) throws -> String {
        let path = TestHelpers.temporaryDirectory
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

    /// Sample rates people use, and any whole rate
    static let wholeRate: Gen<Int> = .oneOf(
        .element(of: [
            44_100, 48_000, 88_200, 96_000, 176_400, 192_000, 8_000, 11_025, 22_050, 32_000,
        ]),
        .int(in: 1...1_000_000)
    )

    /// How far a rate is from the whole number it rounds to
    static let fraction: Gen<Double> = .oneOf(
        .just(0), .element(of: [0.49, -0.49, 0.25]), .double(in: -0.49...0.49)
    )

    /// The time "mm:ss:ff" names is that many frames, or none when it can't be counted.
    @Test(.hegel(testCases: 1_000))
    func parsingCountsFrames() throws {
        // So many minutes once overflowed the frame count, which crashed
        try property(
            examples: [
                [
                    "minutes": 999_999_999_999_999_999, "seconds": 0, "frames": 0,
                    "zeros": [0, 0, 0],
                ]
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
            let (expected, totalOverflow) = minuteFrames.addingReportingOverflow(
                seconds * 75 + frames)
            if overflow || totalOverflow {
                #expect(CueTime(text) == nil)
                try tc.event("too long to count")
            } else {
                #expect(CueTime(text)?.frames == expected)
                try tc.event("parsed")
            }
        }
    }

    /// A time prints as "mm:ss:ff", with at least two digits in each field, and parses back
    /// to the same time.
    @Test(.hegel(testCases: 1_000))
    func printingRoundTrips() throws {
        // Minutes past 32 bits once printed as a negative number
        try property(examples: [["frames": 9_663_676_416_000]]) { tc in
            let frames = try tc.draw(
                .oneOf(.int(in: 0...(100 * 4_500)), .int(in: 0...Int.max)), named: "frames")
            let time = CueTime(frames: frames)
            #expect(
                time.description.wholeMatch(of: /[0-9]{2,}:[0-9]{2}:[0-9]{2}/) != nil,
                "\(time.description)")
            #expect(CueTime(time.description) == time, "\(time.description)")
        }
    }

    /// Text that is not three fields of ASCII digits, seconds under 60 and frames under 75, is
    /// not a time: a field missing or empty, one too many, out of range, or not a number, a
    /// digit from another script or one with an accent on it included.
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
                    .just(""),
                    .element(of: [
                        "60", "75", "-1", "1.5", "a", " 1", "1 ", "+1", "-0", "+0", "٣", "1\u{301}",
                        "\u{301}1",
                        "１", "²",
                    ]),
                    .string(of: .characters("0123456789:x+-"), count: 0...4),
                    .string(count: 0...4)),
                named: "bad")
            let position = try tc.draw(.int(in: 0...4), named: "position")
            var parts = fields
            parts.insert(bad, at: min(position, parts.count))
            let text = parts.joined(separator: ":")

            let fieldsInText = text.unicodeScalars.split(
                separator: ":", omittingEmptySubsequences: false)
            let isTime =
                fieldsInText.count == 3
                && fieldsInText.allSatisfy {
                    !$0.isEmpty && $0.allSatisfy { ("0"..."9").contains($0) }
                }
                && Int(String(String.UnicodeScalarView(fieldsInText[1]))).map { $0 < 60 } == true
                && Int(String(String.UnicodeScalarView(fieldsInText[2]))).map { $0 < 75 } == true
            if !isTime {
                #expect(CueTime(text) == nil, "\(text.debugDescription)")
            }
        }
    }

    /// A whole number of seconds is that many seconds of samples at any rate that rounds to a
    /// whole number.
    @Test(.hegel(testCases: 1_000))
    func wholeSecondsAreWholeSecondsOfSamples() throws {
        try property { tc in
            let seconds = try tc.draw(.int(in: 0...10_000_000), named: "seconds")
            let rate = try tc.draw(Self.wholeRate, named: "rate")
            let fraction = try tc.draw(Self.fraction, named: "fraction")
            let time = CueTime(frames: seconds * 75)
            #expect(
                time.samples(atSampleRate: Double(rate) + fraction) == Int64(seconds) * Int64(rate))
        }
    }

    /// At a rate that is a whole number of samples a CD frame, as 44.1, 48, 96 and 192 kHz
    /// are, any time is exactly its frames times the samples a frame: nothing under a second
    /// is dropped.
    @Test(.hegel(testCases: 1_000))
    func framesAreExactAtCommonRates() throws {
        try property(
            examples: [
                ["samplesPerFrame": 588, "frames": 1],
                // Frames times the rate overflowed before the division, which made a time
                // whose samples fit past the end of any file
                ["samplesPerFrame": 588, "frames": 209_146_758_205_324],
            ]
        ) { tc in
            let samplesPerFrame = try tc.draw(
                .oneOf(
                    .element(of: [588, 640, 1_176, 1_280, 2_352, 2_560, 147, 294]),
                    .int(in: 1...2_560)),
                named: "samplesPerFrame")
            let frames = try tc.draw(
                .oneOf(.int(in: 0...1_000_000), .int(in: 0...(Int.max / 2_560))), named: "frames")
            let rate = Double(samplesPerFrame * 75)
            #expect(
                CueTime(frames: frames).samples(atSampleRate: rate) == Int64(frames)
                    * Int64(samplesPerFrame))
        }
    }

    /// A later time is never an earlier sample, however long: a time too long to count in
    /// samples is past the end of any file rather than a crash.
    @Test(.hegel(testCases: 1_000))
    func samplesNeverGoBackwards() throws {
        // The longest time once overflowed while counting its samples, which crashed
        try property(
            examples: [["earlier": 0, "later": Int.max, "rate": 44_100, "fraction": 0.0]],
            reaching: ["too long to count"]
        ) { tc in
            let earlier = try tc.draw(
                .oneOf(.int(in: 0...1_000_000), .int(in: 0...Int.max)), named: "earlier")
            let later = try tc.draw(.int(in: earlier...Int.max), named: "later")
            let rate =
                Double(try tc.draw(Self.wholeRate, named: "rate"))
                + (try tc.draw(Self.fraction, named: "fraction"))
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
            let frames = try tc.draw(
                .oneOf(.int(in: 0...1_000_000), .int(in: 0...Int.max)), named: "frames")
            let rate = try tc.draw(
                .oneOf(
                    .element(of: [
                        Double.nan, .infinity, -.infinity, 0, 0.4, 0.5.nextDown, -0.5, -1, -44_100,
                        1e19, -1e19,
                    ]),
                    .double(in: -1e6...0.5.nextDown)),
                named: "rate")
            #expect(CueTime(frames: frames).samples(atSampleRate: rate) == .max)
        }
    }
}

/// `CueSheet.parse` on sheets rendered from a model, spelled every way the format allows:
/// keywords in any case, spaces or tabs between words, any indentation, LF, CRLF or CR line
/// endings mixed in one sheet, a byte order mark, blank lines, quoted and bare values, album
/// lines after the first FILE line, a FILE line inside the track before it, and lines the
/// parser skips.
@Suite("Cue sheet parsing properties", .hegel)
struct CueSheetParsingProperties {
    struct TrackModel: Sendable {
        var number: Int
        var title: String?
        var performer: String?
        var songwriter: String?
        var isrc: String?
        var indexes: [Index]

        /// The lines after TRACK: the metadata, then the indexes
        var fields: [(String, String?)] {
            [
                ("TITLE", title), ("PERFORMER", performer), ("SONGWRITER", songwriter),
                ("ISRC", isrc),
            ]
        }

        var lineCount: Int {
            fields.count { $0.1 != nil } + indexes.count
        }
    }

    struct Index: Sendable {
        var number: Int
        var time: CueTime
    }

    struct FileModel: Sendable {
        var name: String
        var tracks: [TrackModel]
        /// Where the next FILE line goes among the lines of this file's last track, modulo
        /// their count plus one. Past them all is the plain layout. Anywhere earlier is a
        /// pregap that ends this file: the track's later indexes are in the next file, and
        /// its later metadata is still its own.
        var nextFileAt: Int = .max

        /// How many of the last track's lines come before the next FILE line
        var linesBeforeNextFile: Int {
            guard let last = tracks.last else {
                return 0
            }
            return nextFileAt % (last.lineCount + 1)
        }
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
        /// How many album lines come before the first FILE line, modulo their count plus one.
        /// The others come right after it, still before any TRACK.
        var albumLinesFirst: Int = .max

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
                for (trackIndex, model) in file.tracks.enumerated() {
                    var track = CueSheet.Track(number: model.number)
                    track.title = model.title
                    track.performer = model.performer
                    track.songwriter = model.songwriter
                    track.isrc = model.isrc
                    let isCut = trackIndex == file.tracks.count - 1 && fileIndex + 1 < files.count
                    let metadataLines = model.fields.count { $0.1 != nil }
                    for (position, index) in model.indexes.enumerated() {
                        let inNextFile =
                            isCut && metadataLines + position >= file.linesBeforeNextFile
                        track.indexes[index.number] = CueSheet.Position(
                            file: inNextFile ? fileIndex + 1 : fileIndex, time: index.time)
                    }
                    sheet.tracks.append(track)
                }
            }
            return sheet
        }

        /// Whether a track has an index in the FILE after the one its TRACK line is in
        var hasIndexInNextFile: Bool {
            files.indices.dropLast().contains { fileIndex in
                let file = files[fileIndex]
                guard let last = file.tracks.last else {
                    return false
                }
                let metadataLines = last.fields.count { $0.1 != nil }
                return last.indexes.indices.contains {
                    metadataLines + $0 >= file.linesBeforeNextFile
                }
            }
        }

        var values: [String] {
            [title, performer, songwriter, genre, date, discNumber, totalDiscs].compactMap { $0 }
                + files.flatMap { file in
                    [file.name]
                        + file.tracks.flatMap {
                            [$0.title, $0.performer, $0.songwriter].compactMap { $0 }
                        }
                }
        }
    }

    static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace || scalar == "\u{FEFF}"
    }

    /// Whether a value can be written without quotes: it has no whitespace at either end and
    /// does not start with a quote
    static func canBeBare(_ value: String) -> Bool {
        guard let first = value.unicodeScalars.first, let last = value.unicodeScalars.last else {
            return false
        }
        return !isBlank(first) && !isBlank(last) && first != "\""
    }

    /// What a cue sheet can hold: no CR or LF, which end the line. Other line separators, such as
    /// U+0085 and U+2028, are text. A quote is text too, since a quoted value ends at the last
    /// quote of its line.
    static func expressible(_ value: String) -> String {
        String(String.UnicodeScalarView(value.unicodeScalars.filter { $0 != "\n" && $0 != "\r" }))
    }

    /// Values with quotes, whitespace of every kind, and scalars that join the character before
    /// them (combining accents, a zero width joiner, a variation selector) or after them
    /// (U+0D4E), which the parser must not read as part of a quote or a space next to them
    static let value: Gen<String> = Gen.oneOf(
        Gen.string(of: .characters("ab -\""), count: 0...6),
        Gen.string(of: .characters("ab \u{85}\u{2028}\u{0B}\u{0C}"), count: 0...6),
        Gen.string(of: .characters("a \t\"\u{301}\u{0D4E}\u{200D}\u{FE0F}"), count: 0...6),
        Gen.string(count: 0...16)
    )
    .map(expressible)

    static let time: Gen<CueTime> = .oneOf(
        Gen.int(in: 0...(80 * 4_500)).map(CueTime.init(frames:)),
        Gen.int(in: 0...(10_000 * 4_500)).map(CueTime.init(frames:))
    )

    static func track(values value: Gen<String>) -> Gen<TrackModel> {
        Hegel.zip(
            Gen.oneOf(Gen.int(in: 1...99), Gen.int(in: 0...10_000)),
            Gen.optional(value), Gen.optional(value), Gen.optional(value),
            Gen.optional(Gen.string(of: .characters("ABCZ0129"), count: 12...12)),
            Gen.array(
                of: Hegel.zip(Gen.oneOf(Gen.int(in: 0...2), Gen.int(in: 0...99)), time).map(
                    Index.init),
                count: 0...3)
        )
        .map(TrackModel.init)
    }

    static func sheet(values value: Gen<String>) -> Gen<SheetModel> {
        Hegel.zip(
            Gen.optional(value), Gen.optional(value), Gen.optional(value), Gen.optional(value),
            Gen.optional(value), Gen.optional(value), Gen.optional(value),
            Gen.array(
                of: Hegel.zip(
                    value, Gen.array(of: track(values: value), count: 0...4), Gen.int(in: 0...12)
                )
                .map(FileModel.init),
                count: 0...3),
            Gen.int(in: 0...12)
        )
        .map(SheetModel.init)
    }

    static let sheet = sheet(values: value)

    /// How one sheet is spelled
    struct Spelling: Sendable {
        /// The ending of each line in turn
        var lineEndings: [String]
        var byteOrderMark: Bool
        var trailingLineEnding: Bool
        /// Case of each keyword: as is, lowercased, or capitalized
        var keywordCase: [Int]
        var indentation: [String]
        /// What goes between a keyword and its arguments, and between the arguments
        var separators: [String]
        /// Whether each value is written bare when it can be
        var bare: [Bool]
        /// Lines the parser skips, and where they go
        var skipped: [(line: String, position: Int)]
    }

    static let spelling: Gen<Spelling> = Hegel.zip(
        Gen.array(of: Gen.element(of: ["\n", "\r\n", "\r"]), count: 1...4),
        Gen.bool(), Gen.bool(),
        Gen.array(of: Gen.int(in: 0...2), count: 1...8),
        Gen.array(of: Gen.element(of: ["", "  ", "    ", "\t"]), count: 1...8),
        Gen.array(of: Gen.element(of: [" ", "  ", "\t", " \t"]), count: 1...4),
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
    .map {
        Spelling(
            lineEndings: $0, byteOrderMark: $1, trailingLineEnding: $2, keywordCase: $3,
            indentation: $4,
            separators: $5, bare: $6, skipped: $7.map { (line: $0, position: $1) })
    }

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
            canBeBare(value) && next(spelling.bare) ? value : "\"\(value)\""
        }
        func line(_ words: String...) -> String {
            next(spelling.indentation) + words.joined(separator: next(spelling.separators))
        }

        var album: [String] = []
        let remarks: [(String, String?)] = [
            ("GENRE", sheet.genre), ("DATE", sheet.date), ("DISCNUMBER", sheet.discNumber),
            ("TOTALDISCS", sheet.totalDiscs),
        ]
        for (field, value) in remarks {
            if let value {
                album.append(line(keyword("REM"), keyword(field), quoted(value)))
            }
        }
        let albumFields: [(String, String?)] = [
            ("PERFORMER", sheet.performer), ("SONGWRITER", sheet.songwriter),
            ("TITLE", sheet.title),
        ]
        for (field, value) in albumFields {
            if let value {
                album.append(line(keyword(field), quoted(value)))
            }
        }
        let albumFirst =
            sheet.files.isEmpty ? album.count : sheet.albumLinesFirst % (album.count + 1)
        func fileLine(_ file: FileModel) -> String {
            line(keyword("FILE"), quoted(file.name), keyword("WAVE"))
        }

        var lines = Array(album.prefix(albumFirst))
        var nextFileWritten = false
        for (fileIndex, file) in sheet.files.enumerated() {
            if !nextFileWritten {
                lines.append(fileLine(file))
            }
            if fileIndex == 0 {
                lines += album.dropFirst(albumFirst)
            }
            nextFileWritten = false
            for (trackIndex, track) in file.tracks.enumerated() {
                let number = next([String(track.number), String(format: "%02d", track.number)])
                lines.append(line(keyword("TRACK"), number, keyword("AUDIO")))
                var trackLines: [String] = []
                for (field, value) in track.fields {
                    if let value {
                        trackLines.append(line(keyword(field), quoted(value)))
                    }
                }
                for index in track.indexes {
                    trackLines.append(
                        line(
                            keyword("INDEX"), String(format: "%02d", index.number), "\(index.time)")
                    )
                }
                if trackIndex == file.tracks.count - 1, fileIndex + 1 < sheet.files.count {
                    trackLines.insert(
                        fileLine(sheet.files[fileIndex + 1]), at: file.linesBeforeNextFile)
                    nextFileWritten = true
                }
                lines += trackLines
            }
        }
        for skipped in spelling.skipped {
            lines.insert(
                next(spelling.indentation) + skipped.line, at: skipped.position % (lines.count + 1))
        }
        return lines
    }

    /// The lines joined with their endings. Keeping line numbers, an empty line after one that
    /// a CR ends doesn't end with LF: CR and LF in a row are one CRLF, not two endings.
    static func text(_ lines: [String], _ spelling: Spelling, keepingLineNumbers: Bool = false)
        -> String
    {
        var text = spelling.byteOrderMark ? "\u{FEFF}" : ""
        var previous = ""
        for (index, line) in lines.enumerated() {
            text += line
            guard index < lines.count - 1 || spelling.trailingLineEnding else {
                break
            }
            var ending = spelling.lineEndings[index % spelling.lineEndings.count]
            if keepingLineNumbers, line.isEmpty, previous == "\r", ending.hasPrefix("\n") {
                ending = "\r"
            }
            text += ending
            previous = ending
        }
        return text
    }

    /// Whether a scalar joins the character before it
    static func joinsBefore(_ scalar: Unicode.Scalar) -> Bool {
        [.nonspacingMark, .enclosingMark, .spacingMark].contains(scalar.properties.generalCategory)
            || scalar == "\u{200D}" || scalar.properties.isVariationSelector
    }

    /// One line ending, one space, no indentation, values quoted
    static let plain = Spelling(
        lineEndings: ["\n"], byteOrderMark: false, trailingLineEnding: false, keywordCase: [0],
        indentation: [""], separators: [" "], bare: [false], skipped: [])

    static let empty = SheetModel(
        title: nil, performer: nil, songwriter: nil, genre: nil, date: nil, discNumber: nil,
        totalDiscs: nil,
        files: [])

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
                        discNumber: nil, totalDiscs: nil, files: [], albumLinesFirst: 0),
                    "spelling": Self.plain,
                ],
                // A quote and a combining accent are one `Character`, which once kept the quotes
                [
                    "sheet": SheetModel(
                        title: nil, performer: nil, songwriter: nil, genre: nil, date: nil,
                        discNumber: nil, totalDiscs: "\u{301}", files: [], albumLinesFirst: 0),
                    "spelling": Self.plain,
                ],
            ],
            reaching: [
                "several files", "a track with indexes", "a bare value",
                "a line separator in a value",
                "an index in the next file", "album lines after FILE", "mixed line endings",
                "a quote in a value",
                "a joining scalar at a value's edge",
            ]
        ) { tc in
            let sheet = try tc.draw(Self.sheet, named: "sheet")
            let spelling = try tc.draw(Self.spelling, named: "spelling")
            let text = Self.text(Self.lines(sheet, spelling), spelling)

            #expect(CueSheet.parse(text) == .success(sheet.expected), "\(text.debugDescription)")

            if sheet.files.count > 1 { try tc.event("several files") }
            if sheet.files.contains(where: { $0.tracks.contains { !$0.indexes.isEmpty } }) {
                try tc.event("a track with indexes")
            }
            if sheet.hasIndexInNextFile { try tc.event("an index in the next file") }
            if !sheet.files.isEmpty,
                sheet.albumLinesFirst % (Self.albumLineCount(sheet) + 1)
                    < Self.albumLineCount(sheet)
            {
                try tc.event("album lines after FILE")
            }
            if Set(spelling.lineEndings).count > 1 { try tc.event("mixed line endings") }
            if spelling.bare.contains(true) { try tc.event("a bare value") }
            if text.unicodeScalars.contains(where: {
                ["\u{85}", "\u{2028}", "\u{0B}", "\u{0C}"].contains($0)
            }) {
                try tc.event("a line separator in a value")
            }
            if sheet.values.contains(where: { $0.unicodeScalars.contains("\"") }) {
                try tc.event("a quote in a value")
            }
            if sheet.values.contains(where: { value in
                value.unicodeScalars.first.map(Self.joinsBefore) == true
                    || value.unicodeScalars.last == "\u{0D4E}"
            }) {
                try tc.event("a joining scalar at a value's edge")
            }
        }
    }

    static func albumLineCount(_ sheet: SheetModel) -> Int {
        [
            sheet.title, sheet.performer, sheet.songwriter, sheet.genre, sheet.date,
            sheet.discNumber, sheet.totalDiscs,
        ]
        .count { $0 != nil }
    }

    /// Text in the script of a legacy code page, so a sheet saved in one is not ASCII: real
    /// words, as titles are, and any run of its letters
    static func native(_ encoding: String.Encoding) -> Gen<String> {
        let (words, letters): ([String], String) =
            switch encoding {
                case .windowsCP1251:
                    (
                        [
                            "Группа", "крови", "Кино", "Звезда", "Солнце", "Кукушка", "Ночь",
                            "Пачка", "сигарет",
                        ],
                        "абвгдеёжзийклмнопрстуфхцчшщъыьэюяАБВГДЕЖЗИКЛМНОПРСТУЯ "
                    )
                case .windowsCP1252:
                    (
                        [
                            "Café", "Über", "Straße", "Señorita", "Garçon", "Déjà", "vu", "Noël",
                            "Ça", "€5",
                        ], "aeäéèßüçñöÄÉÜ€–’ "
                    )
                case .isoLatin1:
                    (
                        ["Café", "Über", "Straße", "Señorita", "Garçon", "Déjà", "Noël", "Ça"],
                        "aeäéèßüçñöÄÉÜ "
                    )
                case .shiftJIS:
                    (["花束を君に", "東京", "さくら", "ヒカル", "君の名は", "夜", "ありがとう"], "あいうえおかアイウエオ東京花束君夜 ")
                case .windowsCP1250:
                    (
                        [
                            "Zażółć", "gęślą", "jaźń", "Łódź", "Kraków", "Wiśnia", "Śpiewaj",
                            "Dvořák",
                        ], "aeąćęłńóśźżĄĆĘŁŃÓŚŹŻčřš "
                    )
                case .windowsCP1253:
                    (
                        ["Ζορμπάς", "Μίκης", "Θεοδωράκης", "Αγάπη", "θάλασσα", "Ελλάδα"],
                        "αβγδεζηθικλμνξοπρστυφχψωάέήίόύώΑΒΓΔΕΖΗΘ "
                    )
                default: ([], "")
            }
        guard !words.isEmpty else {
            return value
        }
        let phrase = Gen.array(of: Gen.element(of: words), count: 1...3).map {
            $0.joined(separator: " ")
        }
        return Gen.oneOf(
            phrase, phrase, Gen.string(of: .characters(letters), count: 1...12).map(expressible))
    }

    static let encodings: [String.Encoding] = [
        .utf8, .utf16, .isoLatin1, .windowsCP1251, .windowsCP1252, .shiftJIS, .windowsCP1250,
        .windowsCP1253,
    ]

    /// Which family of legacy code pages an encoding is in
    static func family(_ encoding: String.Encoding) -> String {
        switch encoding {
            case .windowsCP1251: "Cyrillic"
            case .shiftJIS: "Japanese"
            case .utf16: "UTF-16"
            case .windowsCP1250: "Central European"
            case .windowsCP1253: "Greek"
            default: "Western"
        }
    }

    /// The text in an encoding, or nil if the encoding can't hold it. A legacy code page gets
    /// one scalar at a time: Foundation on Linux hangs or traps on a character followed by a
    /// zero-width joiner, and turns a joiner alone into no bytes, though no code page holds one.
    static func encoded(_ text: String, _ encoding: String.Encoding) -> Data? {
        guard ![.utf8, .utf16].contains(encoding) else {
            return text.data(using: encoding, allowLossyConversion: false)
        }
        var data = Data()
        for scalar in text.unicodeScalars {
            guard
                let bytes = String(Character(scalar)).data(
                    using: encoding, allowLossyConversion: false),
                !bytes.isEmpty
            else {
                return nil
            }
            data.append(bytes)
        }
        return data
    }

    /// A sheet saved in an encoding, as a file, and the encoding it was saved in. Most of its
    /// values are in the encoding's script. With `anyText`, some are anything, which the
    /// encoding cannot always hold. Text that it cannot hold is saved as UTF-8.
    static func save(_ tc: TestCase) throws -> (
        sheet: SheetModel, data: Data, encoding: String.Encoding, path: String
    ) {
        let wanted = try tc.draw(.element(of: Self.encodings), named: "encoding")
        let native = Self.native(wanted)
        let anyText = try tc.draw(.bool(probability: 0.25), named: "anyText")
        let sheet = try tc.draw(
            Self.sheet(values: anyText ? .oneOf(native, Self.value) : native), named: "sheet")
        let spelling = try tc.draw(Self.spelling, named: "spelling")
        let text = Self.text(Self.lines(sheet, spelling), spelling)
        let (data, encoding) =
            Self.encoded(text, wanted).map { ($0, wanted) } ?? (Data(text.utf8), .utf8)
        let path = TestHelpers.temporaryDirectory
            .appendingPathComponent("sheet-\(UUID().uuidString).cue").path(percentEncoded: false)
        try data.write(to: URL(fileURLWithPath: path))
        tc.note("saved as \(encoding)")
        return (sheet, data, encoding, path)
    }

    /// A sheet loaded with the encoding it was saved in reads back as written, and the load
    /// reports that encoding.
    @Test(.hegel(testCases: 300))
    func loadingWithItsEncodingReadsTheSheet() throws {
        try property(reaching: ["a legacy encoding"]) { tc in
            let (sheet, _, encoding, path) = try Self.save(tc)
            defer { try? FileManager.default.removeItem(atPath: path) }

            let loaded = CueSheet.load(from: path, encoding: encoding)
            #expect(loaded.map { "\($0.encoding)" } == .success("\(encoding)"))
            #expect(loaded.map(\.sheet) == .success(sheet.expected))
            if ![.utf8, .utf16].contains(encoding) { try tc.event("a legacy encoding") }
        }
    }

    /// Loaded without an encoding, bytes that are valid UTF-8 are read as UTF-8, whatever
    /// they were saved in. Other bytes are detected on macOS: load reports an encoding whose
    /// text parses to the sheet it returns, the saved one reading back the sheet as written,
    /// or reports that it found none, as it always does elsewhere.
    @Test(.hegel(testCases: 600))
    func loadingDetectsTheEncoding() throws {
        #if canImport(Darwin)
        let reaching = [
            "read as UTF-8", "read back Cyrillic", "read back Western", "read back Japanese",
            "read back UTF-16",
            "read back Central European", "read back Greek",
        ]
        #else
        let reaching = ["read as UTF-8", "found no encoding"]
        #endif
        try property(reaching: reaching) { tc in
            let (sheet, data, encoding, path) = try Self.save(tc)
            defer { try? FileManager.default.removeItem(atPath: path) }

            let loaded = CueSheet.load(from: path)
            let reported = loaded.map { "\($0.encoding)" }
            if let utf8 = String(data: data, encoding: .utf8) {
                #expect(reported == .success("\(String.Encoding.utf8)"))
                #expect(loaded.map(\.sheet) == CueSheet.parse(utf8))
                if encoding == .utf8 {
                    #expect(loaded.map(\.sheet) == .success(sheet.expected))
                }
                try tc.event("read as UTF-8")
            } else {
                #if canImport(Darwin)
                switch loaded {
                    case .success(let (loadedSheet, detected)):
                        #expect(detected != .utf8)
                        let decoded = String(data: data, encoding: detected)
                        #expect(decoded.map(CueSheet.parse) == .success(loadedSheet))
                        if detected == encoding {
                            #expect(loadedSheet == sheet.expected)
                        }
                        if loadedSheet == sheet.expected {
                            try tc.event("read back \(Self.family(encoding))")
                        }
                    case .failure(let error):
                        #expect(error == .unknownEncoding(path))
                }
                #else
                #expect(reported == .failure(.unknownEncoding(path)))
                try tc.event("found no encoding")
                #endif
            }
        }
    }

    /// Track and index numbers that are not ASCII digits: signs, decimals, digits of other
    /// scripts or with an accent, a number too large for an `Int`, and any other text
    static let badNumber: Gen<String> = Gen.oneOf(
        Gen.element(of: [
            "X1", "x1", "1.5", "１", "99999999999999999999", "+3", "-1", "1\u{301}", "\u{301}1", "٣",
        ]),
        Gen.string(of: .characters("0123456789xX.+-\u{301}"), count: 1...4),
        Gen.string(count: 1...4)
    )
    .map { token in
        let word = String(
            String.UnicodeScalarView(token.unicodeScalars.filter { !$0.properties.isWhitespace }))
        let isNumber =
            !word.isEmpty && word.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
            && Int(word) != nil
        return word.isEmpty || isNumber ? word + "x" : word
    }

    /// A line that doesn't belong is reported with its own line number, counting blank lines,
    /// whatever line endings the sheet uses: a bad track number, index number or time anywhere,
    /// with the text as written, a TRACK before any FILE, an INDEX before any TRACK.
    @Test(.hegel(testCases: 1_000))
    func errorsNameTheirLine() throws {
        try property(
            examples: [
                // The number was reported uppercased, as "X1", which is not on the line
                [
                    "sheet": Self.empty, "spelling": Self.plain, "kind": 0, "token": "x1",
                    "position": 0,
                ],
                // A sign was taken for part of the number
                [
                    "sheet": Self.empty, "spelling": Self.plain, "kind": 0, "token": "+3",
                    "position": 0,
                ],
            ],
            reaching: [
                "bad track number", "bad time", "bad index number", "missing time",
                "track outside a file",
                "index outside a track", "index after FILE before any TRACK",
            ]
        ) { tc in
            let sheet = try tc.draw(Self.sheet, named: "sheet")
            let spelling = try tc.draw(Self.spelling, named: "spelling")
            var lines = Self.lines(sheet, spelling)
            let kind = try tc.draw(.int(in: 0...4), named: "kind")

            func starts(_ keyword: String) -> (String) -> Bool {
                { $0.trimmingCharacters(in: .whitespaces).uppercased().hasPrefix(keyword) }
            }
            let firstFile = lines.firstIndex(where: starts("FILE")) ?? lines.count
            let firstTrack = lines.firstIndex(where: starts("TRACK")) ?? lines.count
            let expected: CueSheetError
            switch kind {
                case 0:
                    let token = try tc.draw(Self.badNumber, named: "token")
                    let position = try tc.draw(.int(in: 0...lines.count), named: "position")
                    lines.insert("TRACK \(token) AUDIO", at: position)
                    expected = .invalidTrackNumber(line: position + 1, token)
                    try tc.event("bad track number")
                case 1:
                    let position = try tc.draw(.int(in: 0...lines.count), named: "position")
                    let time = try tc.draw(
                        .element(of: ["1:60:00", "00:00:75", "00::00", "1:2:3:4", "x"]),
                        named: "time")
                    lines.insert("  INDEX 01 \(time)", at: position)
                    expected = .invalidTime(line: position + 1, "01 \(time)")
                    try tc.event("bad time")
                case 2:
                    let position = try tc.draw(.int(in: 0...lines.count), named: "position")
                    let token = try tc.draw(.optional(Self.badNumber), named: "token")
                    let arguments = token.map { "\($0) 00:00:00" } ?? "01"
                    lines.insert("INDEX \(arguments)", at: position)
                    expected = .invalidTime(line: position + 1, arguments)
                    try tc.event(token == nil ? "missing time" : "bad index number")
                case 3:
                    let position = try tc.draw(.int(in: 0...firstFile), named: "position")
                    lines.insert("TRACK 01 AUDIO", at: position)
                    expected = .trackOutsideFile(line: position + 1)
                    try tc.event("track outside a file")
                default:
                    let position = try tc.draw(.int(in: 0...firstTrack), named: "position")
                    lines.insert("INDEX 01 00:00:00", at: position)
                    expected = .indexOutsideTrack(line: position + 1)
                    try tc.event("index outside a track")
                    if position > firstFile { try tc.event("index after FILE before any TRACK") }
            }

            let text = Self.text(lines, spelling, keepingLineNumbers: true)
            #expect(CueSheet.parse(text) == .failure(expected), "\(text.debugDescription)")
        }
    }
}
