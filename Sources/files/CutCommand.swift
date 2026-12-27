import ArgumentParser
import FP
import FilesKit
import Foundation

extension Files {
    /// Cuts the audio file of an album into tracks.
    ///
    /// The exit code is 0 if all tracks are written, 1 if one of them fails, and 2 if the cue sheet
    /// is not valid.
    struct CutCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "cut",
            abstract: "Split an album image into tracks using a cue sheet",
            discussion: """
                Cuts each track of a cue sheet out of its audio file, losslessly and with the
                source bit depth. FLAC, WAV and AIFF keep their format; APE and WavPack are
                decoded with ffmpeg (if installed) and written as FLAC. FLAC tracks are tagged
                from the cue sheet.

                Tracks are named "NN - Title", or "NN - Performer - Title" when a track has its
                own performer. Pregaps stay with the track before them.
                """
        )

        @Argument(help: "The cue sheet")
        var cuePath: String

        @Option(
            name: [.short, .long],
            help: "Directory to write the tracks to (default: the cue sheet's directory)")
        var output: String?

        @Option(
            name: .long,
            help: "Cue sheet text encoding as an IANA name, e.g. windows-1251 (default: detect)")
        var encoding: String?

        @Flag(name: .long, help: "Replace track files that already exist")
        var overwrite: Bool = false

        @Flag(name: .long, help: "List the tracks without cutting them")
        var dryRun: Bool = false

        @Flag(name: [.short, .long], help: "Show the source and time range of each track")
        var verbose: Bool = false

        func validate() throws {
            if let encoding, Self.stringEncoding(named: encoding) == nil {
                throw ValidationError(
                    "Unknown encoding '\(OutputFormatter.printable(encoding))'")
            }
        }

        mutating func run() async throws {
            Signals.cleanUpBeforeEnd()
            let tracks = try planTracks().get()
            if dryRun {
                OutputFormatter.printDiagnostic("🔍 DRY RUN - No files will be written", "")
                tracks.forEach { printTrack($0) }
                Status.done(
                    "Dry run: \(Status.count(tracks.count, "track")) in \(albumName(tracks))")
                return
            }
            try await cut(tracks).get()
        }

        /// Reads the cue sheet and plans its tracks. An error in the cue sheet gives exit code 2.
        private func planTracks() -> Result<[CueTrack], ExitCode> {
            CueSheet.load(from: cuePath, encoding: encoding.flatMap(Self.stringEncoding(named:)))
                .tap(noteEncoding)
                .flatMap { $0.sheet.plan(cuePath: cuePath) }
                .tapError(reportCueError)
                .mapError { _ in ExitCode(2) }
        }

        /// Prints an error in the cue sheet.
        private func reportCueError(_ error: CueSheetError) {
            OutputFormatter.printError(error)
            Status.failed(error.localizedDescription)
        }

        /// Tells the user which encoding was detected, because the detection can be wrong.
        private func noteEncoding(_ loaded: CueSheet.Loaded) {
            guard loaded.encoding != .utf8 && encoding == nil else {
                return
            }
            OutputFormatter.printDiagnostic(
                "Read cue sheet as \(String.localizedName(of: loaded.encoding)); pass --encoding if titles look wrong"
            )
        }

        /// Returns the title of the album, or the name of the cue sheet if there is no title.
        private func albumName(_ tracks: [CueTrack]) -> String {
            tracks.first?.tags.album
                ?? URL(fileURLWithPath: cuePath).deletingPathExtension().lastPathComponent
        }

        /// The folder for the tracks. The default is the folder of the cue sheet.
        private var outputDirectory: String {
            output
                ?? URL(fileURLWithPath: cuePath).deletingLastPathComponent()
                .path(percentEncoded: false)
        }

        #if canImport(AVFoundation)
        /// Cuts the tracks and prints each result. If a track fails, the exit code is 1.
        private func cut(_ tracks: [CueTrack]) async -> Result<Void, ExitCode> {
            let album = albumName(tracks)
            Status.working("Cutting \(album)", progress: 0)
            let results = await cutTracks(tracks, to: outputDirectory, overwrite: overwrite)
                .reduce(into: [CueTrackResult]()) { results, result in
                    printResult(result)
                    results.append(result)
                    Status.working(
                        "Cutting \(album) (\(results.count) of \(Status.count(tracks.count, "track")))",
                        progress: results.count * 100 / tracks.count)
                }
            return summarize(results, album: album)
        }

        /// Prints the result of one track.
        private func printResult(_ result: CueTrackResult) {
            result.match(
                { printTrack($0.track, mark: "✓") },
                { failure in
                    printTrack(failure.track, mark: "✗")
                    OutputFormatter.printLine("    Error: \(failure.localizedDescription)")
                }
            )
        }

        /// Prints the number of tracks that succeeded and failed.
        private func summarize(_ results: [CueTrackResult], album: String) -> Result<
            Void, ExitCode
        > {
            let (cut, failed) = results.separate()
            OutputFormatter.printLine()
            OutputFormatter.printLine("Summary: \(cut.count) cut, \(failed.count) failed")
            guard failed.isEmpty else {
                Status.failed(
                    "\(failed.count) of \(Status.count(results.count, "track")) failed cutting \(album)"
                )
                return .failure(ExitCode(1))
            }
            Status.done("Cut \(Status.count(cut.count, "track")) from \(album)")
            return .success(())
        }
        #else
        /// Prints an error, because this command needs Core Audio.
        private func cut(_ tracks: [CueTrack]) async -> Result<Void, ExitCode> {
            OutputFormatter.printDiagnostic("Error: cut requires macOS (Core Audio)")
            return .failure(ExitCode(1))
        }
        #endif

        /// Prints the file name of a track, with an optional mark before it.
        private func printTrack(_ track: CueTrack, mark: String? = nil) {
            OutputFormatter.printLine(
                [mark, track.fileName].compactMap { $0 }.joined(separator: " "))
            if verbose {
                let end = track.end.map(String.init(describing:)) ?? "end"
                let source = (track.source as NSString).lastPathComponent
                OutputFormatter.printLine("    \(source) \(track.start)–\(end)")
            }
        }

        /// Returns the encoding for an IANA name, such as `windows-1251` or `shift_jis`.
        ///
        /// - Returns: The encoding, or `nil` if the name is unknown. Linux supports only `utf-8`.
        static func stringEncoding(named name: String) -> String.Encoding? {
            #if canImport(Darwin)
            let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard encoding != kCFStringEncodingInvalidId else {
                return nil
            }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
            #else
            return name.lowercased() == "utf-8" ? .utf8 : nil
            #endif
        }
    }
}
