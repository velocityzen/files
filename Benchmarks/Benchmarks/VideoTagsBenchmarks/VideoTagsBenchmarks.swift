import Benchmark
import BenchmarkSupport
import VideoTags

// `VideoTags.read` on a sample of each format, and on an MP4 file with 20 MB of pictures before
// its tags, which must cost what the small one costs. The files are in the disk cache after
// warmup. "(baseline)" is the hand-written floor: opening a file and reading its first 64
// bytes.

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
    } teardown: {
        MediaFixture.remove(large)
    }
}
