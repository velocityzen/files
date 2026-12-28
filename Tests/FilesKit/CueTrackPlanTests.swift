import FP
import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("Cue track planning")
struct CueTrackPlanTests {
    private static let threeTracks = """
        PERFORMER "The Band"
        TITLE "Album"
        REM DATE 1999
        REM GENRE Rock
        FILE "album.wav" WAVE
          TRACK 01 AUDIO
            TITLE "Intro"
            INDEX 00 00:00:00
            INDEX 01 00:00:32
          TRACK 02 AUDIO
            TITLE "Song: Two?"
            PERFORMER "Guest"
            SONGWRITER "Writer"
            INDEX 00 01:58:00
            INDEX 01 02:00:00
          TRACK 03 AUDIO
            PERFORMER "The Band"
            INDEX 01 03:00:00
        """

    @Test("Tracks run from INDEX 01 to the next INDEX 01; the first starts at 0")
    func ranges() throws {
        let (tracks, directory) = try plan(Self.threeTracks, audio: ["album.flac"])
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(
            tracks.map(\.start) == [CueTime(frames: 0), CueTime("02:00:00"), CueTime("03:00:00")])
        #expect(tracks.map(\.end) == [CueTime("02:00:00"), CueTime("03:00:00"), nil])
        // album.wav was re-encoded to FLAC after the cue sheet was written
        #expect(tracks.allSatisfy { $0.source.hasSuffix("/album.flac") })
    }

    @Test("Names tracks NN - Title and adds a performer only when it differs")
    func names() throws {
        let (tracks, directory) = try plan(Self.threeTracks, audio: ["album.flac"])
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(
            tracks.map(\.fileName) == [
                "01 - Intro.flac",
                "02 - Guest - Song_ Two_.flac",
                "03 - Track 03.flac",
            ])
    }

    @Test("Tags come from the track, falling back to the album")
    func tags() throws {
        let (tracks, directory) = try plan(Self.threeTracks, audio: ["album.flac"])
        defer { try? FileManager.default.removeItem(at: directory) }

        let second = tracks[1].tags
        #expect(second.title == "Song: Two?")
        #expect(second.artist == "Guest")
        #expect(second.albumArtist == "The Band")
        #expect(second.album == "Album")
        #expect(second.composer == "Writer")
        #expect(second.date == "1999")
        #expect(second.genre == "Rock")
        #expect(second.trackNumber == 2)
        #expect(second.trackTotal == 3)

        #expect(tracks[0].tags.artist == "The Band")
        #expect(tracks[2].tags.title == nil)
        #expect(tracks[2].tags.vorbisComments.contains { $0.key == "TITLE" } == false)
    }

    @Test("A blank performer or songwriter of a track is the same as none")
    func blankValues() throws {
        let (tracks, directory) = try plan(
            """
            PERFORMER "The Band"
            SONGWRITER "Writer"
            FILE "album.flac" WAVE
              TRACK 01 AUDIO
                TITLE "One"
                PERFORMER ""
                SONGWRITER " "
                INDEX 01 00:00:00
            """, audio: ["album.flac"])
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(tracks.map(\.fileName) == ["01 - One.flac"])
        #expect(tracks[0].tags.artist == "The Band")
        #expect(tracks[0].tags.composer == "Writer")
    }

    @Test("Across files, a track ends with its file and the next file starts at 0")
    func multipleFiles() throws {
        let (tracks, directory) = try plan(
            """
            FILE "01.wav" WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                INDEX 00 04:10:00
            FILE "02.wav" WAVE
                INDEX 01 00:00:00
              TRACK 03 AUDIO
                INDEX 01 03:00:00
            """, audio: ["01.wav", "02.wav"])
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(
            tracks.map { ($0.source as NSString).lastPathComponent } == [
                "01.wav", "02.wav", "02.wav",
            ])
        #expect(tracks[0].end == nil)
        #expect(tracks[1].start == CueTime(frames: 0))
        #expect(tracks[1].end == CueTime("03:00:00"))
        #expect(tracks[1].fileName == "02 - Track 02.wav")
    }

    @Test("Finds the audio by the cue's own name, or by the last path component")
    func sourceResolution() throws {
        let single = """
            FILE "Something Else.wav" WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
            """
        let (byCueName, first) = try plan(single, audio: ["album.ape"])
        defer { try? FileManager.default.removeItem(at: first) }
        #expect(byCueName[0].source.hasSuffix("/album.ape"))
        // APE is written as FLAC
        #expect(byCueName[0].fileName == "01 - Track 01.flac")

        let windowsPath = """
            FILE "C:\\Rips\\Image.wv" WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
            """
        let (byComponent, second) = try plan(windowsPath, audio: ["Image.wv"])
        defer { try? FileManager.default.removeItem(at: second) }
        #expect(byComponent[0].source.hasSuffix("/Image.wv"))
    }

    @Test(
        "The content of the audio file decides the format of its tracks, not the extension",
        arguments: [
            ("a.wv", "RIFF\0\0\0\0WAVE", "wav"), ("a.flac", "RF64\0\0\0\0WAVE", "wav"),
            ("a.wav", "fLaC", "flac"), ("a.wav", "wvpk", "flac"),
            ("a.wav", "FORM\0\0\0\0AIFF", "aiff"), ("a.AIFC", "FORM\0\0\0\0AIFC", "aifc"),
            // Such a file is damaged, which only the cut reports
            ("a.aif", "Not audio", "aif"),
        ])
    func contentDecides(name: String, content: String, output: String) throws {
        let directory = try TestHelpers.createTestDirectory(files: [name: content])
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent(name).path(percentEncoded: false)
        #expect(try AudioSource.make(path: path).get().outputExtension == output)
    }

    @Test("Music that a cut cannot keep is refused, also with the extension of another format")
    func unsupportedContent() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["a.flac": "OggS"])
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("a.flac").path(percentEncoded: false)
        #expect(throws: CueSheetError.unsupportedFormat(path)) {
            try AudioSource.make(path: path).get()
        }
    }

    @Test("Reports missing audio, unsupported formats and bad track order")
    func planErrors() throws {
        let missing = try writeAlbum(
            "FILE \"gone.flac\" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:00", audio: [])
        defer { try? FileManager.default.removeItem(at: missing.directory) }
        #expect(throws: CueSheetError.missingAudioFile("gone.flac")) {
            try missing.sheet.plan(cuePath: missing.cuePath).get()
        }

        // Each FILE is looked for, not only the first
        let secondMissing = try writeAlbum(
            "FILE \"a.wav\" WAVE\nTRACK 01 AUDIO\nINDEX 01 00:00:00\nFILE \"b.wav\" WAVE\nTRACK 02 AUDIO\nINDEX 01 00:00:00",
            audio: ["a.wav"])
        defer { try? FileManager.default.removeItem(at: secondMissing.directory) }
        #expect(throws: CueSheetError.missingAudioFile("b.wav")) {
            try secondMissing.sheet.plan(cuePath: secondMissing.cuePath).get()
        }

        let mp3 = try writeAlbum(
            "FILE \"a.mp3\" MP3\nTRACK 01 AUDIO\nINDEX 01 00:00:00", audio: ["a.mp3"])
        defer { try? FileManager.default.removeItem(at: mp3.directory) }
        #expect(throws: CueSheetError.self) {
            try mp3.sheet.plan(cuePath: mp3.cuePath).get()
        }

        let noStart = try writeAlbum(
            "FILE \"a.wav\" WAVE\nTRACK 01 AUDIO\nINDEX 00 00:00:00", audio: ["a.wav"])
        defer { try? FileManager.default.removeItem(at: noStart.directory) }
        #expect(throws: CueSheetError.missingStart(track: 1)) {
            try noStart.sheet.plan(cuePath: noStart.cuePath).get()
        }

        let backwards = try writeAlbum(
            "FILE \"a.wav\" WAVE\nTRACK 01 AUDIO\nINDEX 01 01:00:00\nTRACK 02 AUDIO\nINDEX 01 00:30:00",
            audio: ["a.wav"])
        defer { try? FileManager.default.removeItem(at: backwards.directory) }
        #expect(throws: CueSheetError.tracksOutOfOrder(track: 2)) {
            try backwards.sheet.plan(cuePath: backwards.cuePath).get()
        }

        #expect(throws: CueSheetError.noTracks) {
            try CueSheet().plan(cuePath: "/tmp/a.cue").get()
        }
    }

    @Test("Titles that differ only in the letter case get a suffix")
    func duplicatesInOtherLetterCase() throws {
        #expect(
            TrackFileName.deduplicated(["1 - Straße.flac", "1 - STRASSE.flac", "1 - straße.flac"])
                == ["1 - Straße.flac", "1 - STRASSE (2).flac", "1 - straße (3).flac"])
    }

    @Test("Duplicate titles get a suffix so no track overwrites another")
    func duplicateNames() throws {
        let (tracks, directory) = try plan(
            """
            FILE "a.wav" WAVE
              TRACK 01 AUDIO
                TITLE "Same"
                INDEX 01 00:00:00
              TRACK 01 AUDIO
                TITLE "Same"
                INDEX 01 01:00:00
            """, audio: ["a.wav"])
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(tracks.map(\.fileName) == ["01 - Same.wav", "01 - Same (2).wav"])
    }

    // MARK: - Helpers

    private func plan(_ text: String, audio: [String]) throws -> ([CueTrack], URL) {
        let album = try writeAlbum(text, audio: audio)
        return try album.sheet.plan(cuePath: album.cuePath)
            .tapError { _ in try? FileManager.default.removeItem(at: album.directory) }
            .map { ($0, album.directory) }
            .get()
    }

    /// Writes album.cue and empty audio files into a new directory
    private func writeAlbum(_ text: String, audio: [String]) throws -> (
        sheet: CueSheet, cuePath: String, directory: URL
    ) {
        var files = ["album.cue": text]
        for name in audio {
            files[name] = ""
        }
        let directory = try TestHelpers.createTestDirectory(files: files)
        let cuePath = directory.appendingPathComponent("album.cue").path(percentEncoded: false)
        return (try CueSheet.parse(text).get(), cuePath, directory)
    }
}

// MARK: - Properties

/// `CueSheet.plan` against its documented layout: a track runs from its INDEX 01 to the next
/// track's INDEX 01 in the same file, or to the end of its file. The first track of each file
/// starts at the beginning of the file, so no audio is dropped. Names never collide.
@Suite("Cue track planning properties", .hegel)
struct CueTrackPlanProperties {
    static let audioFiles = ["a.flac", "b.wav", "c.AIFF", "d.ape", "e.wv", "f.aif"]

    struct Layout: Sendable, CustomStringConvertible {
        var files: [String]
        /// The audio on disk for each FILE: its own name, the same name with another audio
        /// extension, or, for a sheet with one FILE, the cue sheet's name
        var created: [String]
        /// Per track: its number, the file its INDEX 01 is in and when, its INDEX 00, title
        /// and performer
        var tracks: [TrackLayout]
        var album: AlbumLayout

        var description: String {
            "files: \(files), created: \(created), album: \(album)\n"
                + tracks.map { "  \($0)" }.joined(separator: "\n")
        }

        var sheet: CueSheet {
            var sheet = CueSheet()
            sheet.title = album.title
            sheet.performer = album.performer
            sheet.songwriter = album.songwriter
            sheet.genre = album.genre
            sheet.date = album.date
            sheet.discNumber = album.discNumber
            sheet.totalDiscs = album.totalDiscs
            sheet.files = files
            sheet.tracks = tracks.map { layout in
                var track = CueSheet.Track(number: layout.number)
                track.title = layout.title
                track.performer = layout.performer
                track.songwriter = layout.songwriter
                track.isrc = layout.isrc
                if let start = layout.start {
                    track.indexes[1] = CueSheet.Position(
                        file: layout.file, time: CueTime(frames: start))
                    if let pregap = layout.pregap {
                        track.indexes[0] = CueSheet.Position(
                            file: layout.file, time: CueTime(frames: pregap))
                    }
                }
                return track
            }
            return sheet
        }
    }

    struct AlbumLayout: Sendable {
        var title: String?
        var performer: String?
        var songwriter: String?
        var genre: String?
        var date: String?
        var discNumber: String?
        var totalDiscs: String?

        init(
            title: String? = nil, performer: String? = nil, songwriter: String? = nil,
            genre: String? = nil,
            date: String? = nil, discNumber: String? = nil, totalDiscs: String? = nil
        ) {
            self.title = title
            self.performer = performer
            self.songwriter = songwriter
            self.genre = genre
            self.date = date
            self.discNumber = discNumber
            self.totalDiscs = totalDiscs
        }
    }

    struct TrackLayout: Sendable, CustomStringConvertible {
        var number: Int
        var file: Int
        var start: Int?
        var pregap: Int?
        var title: String?
        var performer: String?
        var songwriter: String?
        var isrc: String?

        var description: String {
            "TRACK \(number) file \(file) start \(start.map(String.init) ?? "none") pregap \(pregap.map(String.init) ?? "none") title \(title.debugDescription) performer \(performer.debugDescription) songwriter \(songwriter.debugDescription) isrc \(isrc.debugDescription)"
        }
    }

    /// Names that repeat ignoring case, that are empty or blank, that hold a slash or are all
    /// dots, and any text
    static let name: Gen<String> = .oneOf(
        .element(of: ["Song", "song", "SONG", "Intro", "", "  ", "a/b", "..."]),
        .element(of: ["Song", "song", "SONG"]),
        .string(count: 0...8)
    )

    static let performer: Gen<String> = .oneOf(
        .element(of: ["Band", "Guest", "", " "]), .element(of: ["Band", "Guest"]),
        .string(count: 0...4))

    static let field: Gen<String?> = .optional(
        .oneOf(.element(of: ["1", "2", "Rock", "1999"]), .string(count: 0...6)))

    /// Layouts whose files each hold a run of tracks. `ordered` keeps every start after the one
    /// before it in the same file. Otherwise starts can tie or go back, and some go missing.
    static func layout(ordered: Bool) -> Gen<Layout> {
        Gen { tc in
            let fileCount = try tc.draw(.int(in: 1...3))
            let files = Array(
                try tc.draw(.element(of: [audioFiles, audioFiles.reversed()])).prefix(fileCount))
            var created: [String] = []
            for file in files {
                let stem = (file as NSString).deletingPathExtension
                let ownExtension = (file as NSString).pathExtension.lowercased()
                let others = AudioSource.extensions.filter { $0 != ownExtension }
                switch try tc.draw(.int(in: 0...(files.count == 1 ? 2 : 1))) {
                    case 0: created.append(file)
                    case 1: created.append("\(stem).\(try tc.draw(.element(of: others)))")
                    default:
                        created.append("album.\(try tc.draw(.element(of: AudioSource.extensions)))")
                }
            }
            let missingRate = ordered ? 0 : try tc.draw(.element(of: [0.0, 0.2]))
            var tracks: [TrackLayout] = []
            for file in files.indices {
                var time = try tc.draw(.oneOf(.just(0), .int(in: 0...10_000)))
                for _ in 0..<(try tc.draw(.int(in: 0...4))) {
                    let gap =
                        ordered
                        ? try tc.draw(.int(in: 1...20_000)) : try tc.draw(.int(in: -2...20_000))
                    time = max(0, time + gap)
                    let missing = try tc.draw(.bool(probability: missingRate))
                    tracks.append(
                        TrackLayout(
                            // Numbers can repeat, so names do
                            number: try tc.draw(
                                .oneOf(
                                    .just(tracks.count + 1), .element(of: [1, 2]), .int(in: 0...120)
                                )),
                            file: file,
                            start: missing ? nil : time,
                            pregap: try tc.draw(.optional(.int(in: 0...time))),
                            title: try tc.draw(.optional(name)),
                            performer: try tc.draw(.optional(performer)),
                            songwriter: try tc.draw(field),
                            isrc: try tc.draw(
                                .optional(.string(of: .characters("ABCZ0129"), count: 12...12)))))
                }
            }
            let album = AlbumLayout(
                title: try tc.draw(field), performer: try tc.draw(.optional(performer)),
                songwriter: try tc.draw(field),
                genre: try tc.draw(field), date: try tc.draw(field), discNumber: try tc.draw(field),
                totalDiscs: try tc.draw(field))
            return Layout(files: files, created: created, tracks: tracks, album: album)
        }
    }

    /// Plans the sheet with its audio present, empty, next to the cue sheet
    static func plan(_ layout: Layout) throws -> (
        result: Result<[CueTrack], CueSheetError>, directory: String
    ) {
        let directory = try TestHelpers.createTestDirectory(
            files: Dictionary(uniqueKeysWithValues: layout.created.map { ($0, "") }))
        let path = directory.path(percentEncoded: false)
        return (
            layout.sheet.plan(cuePath: (path as NSString).appendingPathComponent("album.cue")), path
        )
    }

    /// The extension a cut of this source gets: its own, the usual one for WAV, or FLAC for APE
    /// and WavPack
    static func outputExtension(_ source: String) -> String {
        let pathExtension = (source as NSString).pathExtension.lowercased()
        return switch pathExtension {
            case "ape", "wv": "flac"
            case "wave", "bwf", "rf64": "wav"
            default: pathExtension
        }
    }

    static func isBlank(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { $0.properties.isWhitespace || $0 == "\u{FEFF}" }
    }

    /// The value of a track, or `nil` if it is blank, which is the same as none
    static func given(_ value: String?) -> String? {
        value.flatMap { isBlank($0) ? nil : $0 }
    }

    static func isBlankOrDots(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy {
            $0.properties.isWhitespace || $0 == "\u{FEFF}" || $0 == "."
        }
    }

    /// Every track of an ordered sheet becomes one cut, in order. Within each file the cuts
    /// tile the audio found for it: the first starts at 0, each ends where the next starts, and
    /// the last runs to the end of the file.
    @Test(.hegel(testCases: 300))
    func tracksTileEachFile() throws {
        try property(
            reaching: [
                "several tracks in a file", "a file whose first track starts late",
                "audio under another name",
            ]
        ) { tc in
            let layout = try tc.draw(Self.layout(ordered: true), named: "layout")
            let (result, directory) = try Self.plan(layout)
            defer { try? FileManager.default.removeItem(atPath: directory) }

            guard !layout.tracks.isEmpty else {
                #expect(result == .failure(.noTracks))
                return
            }
            let cuts = try #require(try? result.get(), "\(result)")
            #expect(cuts.map(\.number) == layout.tracks.map(\.number))
            for file in layout.files.indices {
                let inFile = zip(layout.tracks, cuts).filter { $0.0.file == file }.map(\.1)
                guard let first = inFile.first, let last = inFile.last else {
                    continue
                }
                #expect(first.start == .zero)
                #expect(last.end == nil)
                for (cut, next) in zip(inFile, inFile.dropFirst()) {
                    #expect(cut.end == next.start)
                }
                #expect(
                    inFile.allSatisfy {
                        $0.source
                            == (directory as NSString).appendingPathComponent(layout.created[file])
                    })
                if inFile.count > 1 { try tc.event("several tracks in a file") }
                if layout.tracks.first(where: { $0.file == file })?.start != 0 {
                    try tc.event("a file whose first track starts late")
                }
                if layout.created[file] != layout.files[file] {
                    try tc.event("audio under another name")
                }
            }
            // The others start at their INDEX 01
            for index in layout.tracks.indices.dropFirst()
            where layout.tracks[index - 1].file == layout.tracks[index].file {
                #expect(cuts[index].start == CueTime(frames: layout.tracks[index].start ?? -1))
            }
        }
    }

    /// Whether a cut's name is the stem and extension it should have, with " (n)" between them
    /// when an earlier cut took that name. Compared a scalar at a time, since a stem can end
    /// with a scalar that joins the dot after it.
    static func isNamed(_ name: String, stem: String, extension pathExtension: String) -> Bool {
        let scalars = Array(name.unicodeScalars)
        let head = Array(stem.unicodeScalars)
        let tail = Array(".\(pathExtension)".unicodeScalars)
        guard scalars.count >= head.count + tail.count, scalars.starts(with: head),
            scalars.reversed().starts(with: tail.reversed())
        else {
            return false
        }
        let suffix = String(
            String.UnicodeScalarView(scalars[head.count..<(scalars.count - tail.count)]))
        return suffix.isEmpty || suffix.wholeMatch(of: /\ \(([2-9]|[1-9][0-9]+)\)/) != nil
    }

    /// Cut file names never collide ignoring case. Each is "NN - Title.ext", or
    /// "NN - Performer - Title.ext" when the track's performer differs from the album's, made
    /// safe, with the number padded to the sheet's widest, "Track NN" for a title that is
    /// missing or holds only whitespace and dots, and the output extension of the audio found
    /// for its file.
    @Test(.hegel(testCases: 300))
    func namesFollowTheTracks() throws {
        // An empty TITLE once named the cut "01.flac"
        let emptyTitle = Layout(
            files: ["a.flac"], created: ["a.flac"],
            tracks: [
                TrackLayout(
                    number: 1, file: 0, start: 1, pregap: nil, title: "", performer: nil,
                    songwriter: nil, isrc: nil)
            ],
            album: AlbumLayout())
        // A title of dots once named the cut "01 -.flac"
        var dotsTitle = emptyTitle
        dotsTitle.tracks[0].title = "..."
        try property(
            examples: [["layout": emptyTitle], ["layout": dotsTitle]],
            reaching: [
                "a repeated name", "a performer in the name", "a track without a title",
                "audio under another name",
            ]
        ) { tc in
            let layout = try tc.draw(Self.layout(ordered: true), named: "layout")
            try tc.assume(!layout.tracks.isEmpty)
            let (result, directory) = try Self.plan(layout)
            defer { try? FileManager.default.removeItem(atPath: directory) }
            let cuts = try #require(try? result.get(), "\(result)")

            #expect(Set(cuts.map { $0.fileName.lowercased() }).count == cuts.count)
            let width = max(2, String(layout.tracks.map(\.number).max() ?? 0).count)
            for (track, cut) in zip(layout.tracks, cuts) {
                let number =
                    String(repeating: "0", count: max(0, width - String(track.number).count))
                    + String(track.number)
                let performer = track.performer.flatMap {
                    Self.isBlank($0) || $0 == layout.album.performer ? nil : $0
                }
                let title =
                    track.title.flatMap { Self.isBlankOrDots($0) ? nil : $0 } ?? "Track \(number)"
                let stem = FileName.sanitized(
                    ([number] + [performer].compactMap { $0 } + [title]).joined(separator: " - "))
                let output = Self.outputExtension(layout.created[track.file])
                #expect(
                    Self.isNamed(cut.fileName, stem: stem, extension: output),
                    "\(cut.fileName) for \(stem).\(output)")
                if performer != nil { try tc.event("a performer in the name") }
                if track.title.map(Self.isBlankOrDots) != false {
                    try tc.event("a track without a title")
                }
                if cut.fileName != "\(stem).\(output)" { try tc.event("a repeated name") }
                if layout.created[track.file] != layout.files[track.file] {
                    try tc.event("audio under another name")
                }
            }
        }
    }

    /// Each cut is tagged with its track's title, ISRC, number, and the number of tracks. It has
    /// the track's performer and songwriter, or the album's when the track has none. It also has
    /// the album's title, performer, genre, date and disc fields.
    @Test(.hegel(testCases: 300))
    func tagsFollowTheTracks() throws {
        try property(reaching: ["a track's own performer", "the album's songwriter"]) { tc in
            let layout = try tc.draw(Self.layout(ordered: true), named: "layout")
            try tc.assume(!layout.tracks.isEmpty)
            let (result, directory) = try Self.plan(layout)
            defer { try? FileManager.default.removeItem(atPath: directory) }
            let cuts = try #require(try? result.get(), "\(result)")

            for (track, cut) in zip(layout.tracks, cuts) {
                let album = layout.album
                let expected = AudioTags(
                    title: track.title, artist: Self.given(track.performer) ?? album.performer,
                    album: album.title,
                    albumArtist: album.performer,
                    composer: Self.given(track.songwriter) ?? album.songwriter,
                    genre: album.genre, date: album.date, isrc: track.isrc,
                    trackNumber: track.number,
                    trackTotal: layout.tracks.count, discNumber: album.discNumber,
                    discTotal: album.totalDiscs)
                #expect(cut.tags == expected)
                if Self.given(track.performer) != nil { try tc.event("a track's own performer") }
                if track.songwriter == nil, album.songwriter != nil {
                    try tc.event("the album's songwriter")
                }
            }
        }
    }

    /// A sheet with a track that has no INDEX 01, or that starts no later than the track before
    /// it in the same file, is rejected, naming the first such track.
    @Test(.hegel(testCases: 300))
    func misorderedOrUnstartedTracksAreRejected() throws {
        try property(reaching: ["missing start", "out of order", "planned"]) { tc in
            let layout = try tc.draw(Self.layout(ordered: false), named: "layout")
            try tc.assume(!layout.tracks.isEmpty)
            let (result, directory) = try Self.plan(layout)
            defer { try? FileManager.default.removeItem(atPath: directory) }

            var expected: CueSheetError?
            for (index, track) in layout.tracks.enumerated() {
                guard let start = track.start else {
                    expected = .missingStart(track: track.number)
                    break
                }
                if index + 1 < layout.tracks.count, let next = layout.tracks[index + 1].start,
                    layout.tracks[index + 1].file == track.file, next <= start
                {
                    expected = .tracksOutOfOrder(track: layout.tracks[index + 1].number)
                    break
                }
            }
            switch (expected, result) {
                case (let error?, .failure(let actual)):
                    #expect(actual == error)
                    if case .missingStart = error {
                        try tc.event("missing start")
                    } else {
                        try tc.event("out of order")
                    }
                case (let error?, .success):
                    Issue.record("planned a sheet that should fail with \(error)")
                case (nil, .failure(let error)):
                    Issue.record("planning failed: \(error)")
                case (nil, .success):
                    try tc.event("planned")
            }
        }
    }
}
