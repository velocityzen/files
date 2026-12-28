import Benchmark
import BenchmarkSupport
import Foundation
import ImageTags

// These benchmarks measure `ImageTags.read` with a sample of each format.
//
// One photo has 20 MB of pixels. It must not take longer than a small photo, because the reader
// needs only the headers. The PNG files with many chunks and the HEIC files with many items show
// how long the step to the next part of a file takes.
//
// The files are in the disk cache after the warmup. A name with "(baseline)" is the minimum: it
// opens a file and reads the first 64 bytes.

/// Registers a benchmark that reads one file. The setup of the benchmark makes the file.
func readFile(
    _ name: String, _ tags: [String: String], extension: String,
    scaling: BenchmarkScalingFactor = .kilo, _ contents: @escaping @Sendable () -> Data
) {
    let path = MediaFixture.temporaryPath("image.\(`extension`)")
    Benchmark(name, configuration: .files(tags, scaling: scaling)) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(ImageTags.read(from: path))
        }
    } setup: {
        try MediaFixture.write(contents(), to: path)
        // An error is fast, so the numbers of a file that nobody can read look very good
        _ = try ImageTags.read(from: path).get()
    } teardown: {
        MediaFixture.remove(path)
    }
}

let benchmarks: @Sendable () -> Void = {
    let samples = [
        ("JPEG", "exiftool/image/Canon.jpg"), ("HEIC", "tagged/image/QuickTime.heic"),
        ("AVIF", "tagged/image/QuickTime.avif"), ("PNG", "tagged/image/PNG.png"),
        ("WebP", "tagged/image/RIFF.webp"), ("TIFF", "tagged/image/ExifTool.tif"),
        ("CR2", "exiftool/raw/CanonRaw.cr2"), ("CR3", "exiftool/raw/CanonRaw.cr3"),
        ("NEF", "exiftool/raw/Nikon.nef"), ("RAF", "exiftool/raw/FujiFilm.raf"),
        ("RW2", "exiftool/raw/Panasonic.rw2"),
    ]
    .map { format, name in (format, MediaFixture.sample(name)) }

    Benchmark("read the start (baseline)", configuration: .files(scaling: .kilo)) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(readStart(of: samples[0].1))
        }
    }

    for (format, path) in samples {
        Benchmark("ImageTags.read", configuration: .files(["format": format], scaling: .kilo)) {
            benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(ImageTags.read(from: path))
            }
        }
    }

    let large = MediaFixture.temporaryPath("large.jpg")
    Benchmark("ImageTags.read 20 MB", configuration: .files(["format": "JPEG"], scaling: .kilo)) {
        benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(ImageTags.read(from: large))
        }
    } setup: {
        try MediaFixture.write(MediaFixture.largePhoto(), to: large)
        _ = try ImageTags.read(from: large).get()
    } teardown: {
        MediaFixture.remove(large)
    }

    for (count, scaling) in [(16, BenchmarkScalingFactor.kilo), (1024, .one)] {
        readFile("ImageTags.read chunks", ["n": "\(count)"], extension: "png", scaling: scaling) {
            MediaFixture.png(pixelChunks: count)
        }
        readFile("ImageTags.read items", ["n": "\(count)"], extension: "heic", scaling: scaling) {
            MediaFixture.heic(otherItems: count)
        }
    }
}
