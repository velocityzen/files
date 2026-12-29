import Bytes
import BytesReader
import FileType
import Foundation
import MediaSamples
import Testing

@testable import ImageTags

@Suite("Image samples")
struct ImageSampleTests {
    /// A date as ExifTool prints it
    private static func text(_ date: CaptureDate) -> String {
        String(
            format: "%04d:%02d:%02d %02d:%02d:%02d", date.year, date.month, date.day, date.hour,
            date.minute, date.second)
    }

    @Test(
        "The tags are the ones that ExifTool reads",
        arguments: try MediaSamples.expected(.image) + MediaSamples.expected(.raw))
    func matchExifTool(sample: MediaSamples.Expected) throws {
        let tags = try ImageTags.read(from: sample.path).get()
        #expect(tags.cameraMake == sample.values["Make"])
        #expect(tags.cameraModel == sample.values["Model"])
        #expect(tags.lens == sample.values["LensModel"])
        #expect(
            tags.captureDate.map(Self.text)
                == sample.values["DateTimeOriginal"] ?? sample.values["CreateDate"])
    }

    @Test("The extensions are those of the formats")
    func extensions() {
        #expect(
            ImageTags.fileExtensions.isSuperset(of: [
                "jpg", "jpeg", "jpe", "heic", "heif", "hif", "avif", "png", "webp", "tif", "tiff",
                "dng", "cr2", "cr3", "nef", "arw", "pef", "orf", "rw2", "raf",
            ]))
    }

    @Test(
        "Only the headers are read, a few bytes at a time",
        arguments: [
            ("Canon.jpg", MediaSamples.Kind.image), ("Apple.jpg", .image), ("CanonRaw.cr2", .raw),
            ("CanonRaw.cr3", .raw), ("FujiFilm.raf", .raw), ("Panasonic.rw2", .raw),
        ])
    func cost(name: String, kind: MediaSamples.Kind) throws {
        let start = try Data(contentsOf: URL(filePath: MediaSamples.path(name, kind)))
        let photo = start + Data(count: 20_000_000)
        let reader = ByteReader(photo, limit: 20_000)
        let type = FileType.detect(in: photo)?.type
        let tags = readTags(from: reader, type: type, in: ImageTags.formats)
        #expect(try tags.get().captureDate != nil)
    }
}
