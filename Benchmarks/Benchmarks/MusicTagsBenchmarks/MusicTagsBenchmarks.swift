import Benchmark
import BenchmarkSupport
import Foundation
import MusicTags
import Synchronization

// These benchmarks measure `MusicTags.read` with a sample of each format.
//
// Some files have a cover of 3 MB before the title. Only the reader for unsynchronized ID3v2.3 tags
// must read the cover. The files with many other comments or frames show how long one comment
// takes.
//
// The library shows how many files the readers can read at the same time. The system lets only a few
// threads open files at once, so for files in the disk cache more threads are not always faster.
//
// The files are in the disk cache after the warmup. A name with "(baseline)" is the minimum: it
// opens a file and reads the first 64 bytes.

/// Registers a benchmark that reads one file. The setup of the benchmark makes the file.
func readFile(
    _ name: String, _ tags: [String: String], extension: String,
    scaling: BenchmarkScalingFactor = .kilo, _ contents: @escaping @Sendable () -> Data
) {
    let path = MediaFixture.temporaryPath("music.\(`extension`)")
    Benchmark(name, configuration: .files(tags, scaling: scaling)) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(MusicTags.read(from: path))
        }
    } setup: {
        try MediaFixture.write(contents(), to: path)
        // An error is fast, so the numbers of a file that nobody can read look very good
        _ = try MusicTags.read(from: path).get()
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
    readFile("MusicTags.read 3 MB cover", ["format": "Ogg Vorbis"], extension: "ogg") {
        MediaFixture.oggWithCover()
    }
    readFile(
        "MusicTags.read 3 MB cover", ["format": "ID3v2.3, unsynchronized"], extension: "mp3",
        scaling: .one
    ) {
        MediaFixture.unsynchronizedMP3WithCover()
    }
    for (count, scaling) in [(16, BenchmarkScalingFactor.kilo), (1024, .one)] {
        readFile("MusicTags.read frames", ["n": "\(count)"], extension: "mp3", scaling: scaling) {
            MediaFixture.mp3(otherFrames: count)
        }
    }
    for count in [16, 1024] {
        readFile("MusicTags.read comments", ["n": "\(count)"], extension: "flac") {
            MediaFixture.flac(otherComments: count)
        }
    }

    let library = MusicFixture(count: 1000)
    for threads in [1, 4, 16] {
        var configuration = Benchmark.Configuration.files(["n": "1000", "threads": "\(threads)"])
        // All threads share the counters for memory and retains, and wait for each other there. With
        // these counters, four threads are slower than one.
        configuration.metrics = [.wallClock, .cpuTotal, .syscalls]
        // Without this, the check has its own limits for the times
        configuration.thresholds = [.wallClock: .init(), .cpuTotal: .init(), .syscalls: .init()]
        Benchmark("MusicTags.read library", configuration: configuration) { benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(readAll(library.paths, threads: threads))
            }
        } setup: {
            try library.create()
            let count = readAll(library.paths, threads: threads)
            precondition(count == library.paths.count, "only \(count) files have a title")
        } teardown: {
            library.remove()
        }
    }
}

/// Reads the tags of all files and returns the number of files that have a title.
func readAll(_ paths: [String], threads: Int) -> Int {
    let next = Atomic(0)
    let found = Atomic(0)
    DispatchQueue.concurrentPerform(iterations: threads) { _ in
        while true {
            let index = next.add(1, ordering: .relaxed).oldValue
            guard index < paths.count else {
                return
            }
            if (try? MusicTags.read(from: paths[index]).get())?.title != nil {
                found.add(1, ordering: .relaxed)
            }
        }
    }
    return found.load(ordering: .relaxed)
}
