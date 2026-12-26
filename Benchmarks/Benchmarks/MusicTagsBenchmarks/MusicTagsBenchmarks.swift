import Benchmark
import BenchmarkSupport
import Foundation
import MusicTags

// `MusicTags.read` on a sample of each format, on files with a cover of 3 MB before the title,
// which no reader reads, and on a file with many other comments, to separate the cost of a
// call from the cost of a comment. The files are in the disk cache after warmup. "(baseline)"
// is the hand-written floor: opening a file and reading its first 64 bytes.

/// Registers a benchmark that reads one file, which its setup makes
func readFile(
    _ name: String, _ tags: [String: String], extension: String,
    _ contents: @escaping @Sendable () -> Data
) {
    let path = MediaFixture.temporaryPath("music.\(`extension`)")
    Benchmark(name, configuration: .files(tags, scaling: .kilo)) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(MusicTags.read(from: path))
        }
    } setup: {
        try MediaFixture.write(contents(), to: path)
    } teardown: {
        MediaFixture.remove(path)
    }
}

let benchmarks: @Sendable () -> Void = {
    let samples = [
        ("FLAC", "FLAC.flac"), ("ID3v2.3", "ID3v23.mp3"), ("ID3v2.4", "ID3v24.mp3"),
        ("ID3v1", "ID3v1.mp3"), ("Ogg Vorbis", "Vorbis.ogg"), ("Opus", "Opus.opus"),
        ("WAV", "RIFF.wav"), ("AIFF", "AIFF.aiff"), ("M4A", "M4A.m4a"),
        ("WavPack", "WavPack.wv"), ("WMA", "ASF.wma"),
    ]
    .map { format, name in (format, MediaFixture.sample("tagged/music/\(name)")) }

    Benchmark("read the start (baseline)", configuration: .files(scaling: .kilo)) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(readStart(of: samples[0].1))
        }
    }

    for (format, path) in samples {
        Benchmark("MusicTags.read", configuration: .files(["format": format], scaling: .kilo)) {
            benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(MusicTags.read(from: path))
            }
        }
    }

    readFile("MusicTags.read 3 MB cover", ["format": "ID3v2.4"], extension: "mp3") {
        MediaFixture.mp3WithCover()
    }
    readFile("MusicTags.read 3 MB cover", ["format": "FLAC"], extension: "flac") {
        MediaFixture.flacWithCover()
    }
    for count in [16, 1024] {
        readFile("MusicTags.read comments", ["n": "\(count)"], extension: "flac") {
            MediaFixture.flac(otherComments: count)
        }
    }
}
