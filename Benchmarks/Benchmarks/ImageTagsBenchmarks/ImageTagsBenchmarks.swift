import Benchmark
import BenchmarkSupport
import ImageTags

// `ImageTags.read` on a sample of each format, and on a photo with 20 MB of pixels, which must
// cost what its headers alone cost. The files are in the disk cache after warmup. "(baseline)"
// is the hand-written floor: opening a file and reading its first 64 bytes.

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
    } teardown: {
        MediaFixture.remove(large)
    }
}
