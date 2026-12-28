import Benchmark
import BenchmarkSupport
import VideoTags

// These benchmarks measure `VideoTags.read` with a sample of each format.
//
// One MP4 file has 20 MB of pictures before its tags. It must not take longer than the small file.
// Another has its index at the end, with large tracks before the tags. The reader must go around in
// this index several times, so the number of system calls shows if it reads the same part again.
// The MKV files with tags for each track show how long one tag takes.
//
// The files are in the disk cache after the warmup. A name with "(baseline)" is the minimum: it
// opens a file and reads the first 64 bytes.

let benchmarks: @Sendable () -> Void = {
    let samples = [
        ("MP4", "tagged/video/MP4.mp4"), ("MOV with keys", "tagged/video/Keys.mov"),
        ("MOV of a camera", "exiftool/video/QuickTime.mov"),
        ("MKV", "tagged/video/Matroska.mkv"), ("MKV, tags at the end", "tagged/video/Levels.mkv"),
        ("WebM", "tagged/video/WebM.webm"), ("AVI", "tagged/video/AVI.avi"),
    ]
    .map { format, name in (format, MediaFixture.sample(name)) }

    Benchmark("read the start (baseline)", configuration: .files(scaling: .kilo)) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(readStart(of: samples[0].1))
        }
    }

    for (format, path) in samples {
        Benchmark("VideoTags.read", configuration: .files(["format": format], scaling: .kilo)) {
            benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(VideoTags.read(from: path))
            }
        }
    }

    let large = MediaFixture.temporaryPath("large.mp4")
    Benchmark("VideoTags.read 20 MB", configuration: .files(["format": "MP4"], scaling: .kilo)) {
        benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(VideoTags.read(from: large))
        }
    } setup: {
        try MediaFixture.write(MediaFixture.largeVideo(), to: large)
        // An error is fast, so the numbers of a file that nobody can read look very good
        _ = try VideoTags.read(from: large).get()
    } teardown: {
        MediaFixture.remove(large)
    }

    let indexed = MediaFixture.temporaryPath("indexed.mp4")
    Benchmark("VideoTags.read, index at the end", configuration: .files(scaling: .kilo)) {
        benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(VideoTags.read(from: indexed))
        }
    } setup: {
        try MediaFixture.write(MediaFixture.mp4(indexedTracks: 2), to: indexed)
        _ = try VideoTags.read(from: indexed).get()
    } teardown: {
        MediaFixture.remove(indexed)
    }

    for (count, scaling) in [(16, BenchmarkScalingFactor.kilo), (256, .one)] {
        let path = MediaFixture.temporaryPath("tracks.mkv")
        Benchmark(
            "VideoTags.read track tags", configuration: .files(["n": "\(count)"], scaling: scaling)
        ) { benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(VideoTags.read(from: path))
            }
        } setup: {
            try MediaFixture.write(MediaFixture.mkv(taggedTracks: count), to: path)
            _ = try VideoTags.read(from: path).get()
        } teardown: {
            MediaFixture.remove(path)
        }
    }
}
