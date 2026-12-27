import Benchmark
import BenchmarkSupport
import FilesKit

// These benchmarks measure the steps to cut an album: parse the cue sheet, plan the tracks, and cut
// the audio file. They use the album that AlbumFixture makes.
//
// A typical album has 12 tracks. The maximum on a CD is 99 tracks.

let benchmarks: @Sendable () -> Void = {
    for tracks in [12, 99] {
        let tags = ["tracks": "\(tracks)"]
        let album = AlbumFixture(tracks: tracks)
        let text = album.cueSheet

        Benchmark("CueSheet.parse", configuration: .files(tags)) { benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(CueSheet.parse(text))
            }
        }

        // The plan looks for the audio file of each track, so it reads the disk
        Benchmark("CueSheet.plan", configuration: .files(tags)) {
            (benchmark: Benchmark, sheet: CueSheet) in
            for _ in benchmark.scaledIterations {
                blackHole(sheet.plan(cuePath: album.cuePath))
            }
        } setup: {
            try album.createSheet()
            return try CueSheet.parse(text).get()
        } teardown: {
            album.remove()
        }
    }

    #if canImport(AVFoundation)
    // The sandbox of SwiftPM blocks the audio services that AVAudioFile needs. The benchmarks for
    // cuts therefore run only with `swift package --disable-sandbox benchmark`. There is no message
    // without this option, because the plugin starts this program once for each benchmark.
    guard AlbumFixture.canWriteAudio else {
        return
    }

    // The audio has 30 seconds and 10 tracks. A cut of a WAV file only copies samples. A cut of a
    // FLAC file also decodes, encodes and writes tags. Each call replaces the tracks of the
    // previous one.
    for format in ["wav", "flac"] {
        let album = AlbumFixture(tracks: 10, format: format)
        Benchmark("cutTracks", configuration: .files(["format": format])) {
            (benchmark: Benchmark, tracks: [CueTrack]) async in
            for _ in benchmark.scaledIterations {
                for await result in cutTracks(tracks, to: album.output, overwrite: true) {
                    blackHole(result)
                }
            }
        } setup: {
            try album.createAlbum()
            return try CueSheet.parse(album.cueSheet)
                .flatMap { $0.plan(cuePath: album.cuePath) }
                .get()
        } teardown: {
            album.remove()
        }
    }
    #endif
}
