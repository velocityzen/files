import Bytes
import BytesReader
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
        // This newer form of AVIF has no boxes to look in
        guard sample.file != "exiftool/image/Mini.avif" else {
            #expect(ImageTags.read(from: sample.path) == .failure(.unsupportedFormat))
            return
        }
        let tags = try ImageTags.read(from: sample.path).get()
        #expect(tags.cameraMake == sample.values["Make"])
        #expect(tags.cameraModel == sample.values["Model"])
        #expect(tags.lens == sample.values["LensModel"])
        #expect(
            tags.captureDate.map(Self.text)
                == sample.values["DateTimeOriginal"] ?? sample.values["CreateDate"])
    }

    @Test("Every format has a sample with all the tags")
    func everyFormat() throws {
        let full = try MediaSamples.expected(.image).filter { sample in
            ["DateTimeOriginal", "Make", "Model", "LensModel"].allSatisfy {
                sample.values[$0] != nil
            }
        }
        let extensions = Set(full.map { URL(filePath: $0.file).pathExtension })
        #expect(extensions.isSuperset(of: ["jpg", "tif", "heic", "avif", "png", "webp"]))
    }

    @Test("The extensions are those of the formats")
    func extensions() {
        #expect(
            ImageTags.fileExtensions == [
                "jpg", "jpeg", "jpe", "heic", "heif", "hif", "avif", "png", "webp", "tif", "tiff",
                "dng", "cr2", "cr3", "nef", "arw", "pef", "orf", "rw2", "raf",
            ])
    }

    @Test("Every raw format has a sample")
    func everyRawFormat() throws {
        let raw = try MediaSamples.expected(.raw)
        let extensions = Set(raw.map { URL(filePath: $0.file).pathExtension })
        #expect(
            extensions == ["arw", "cr2", "cr3", "dng", "nef", "orf", "pef", "raf", "rw2"])
        #expect(raw.allSatisfy { $0.values["DateTimeOriginal"] != nil })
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
        #expect(try readTags(from: reader, in: ImageTags.formats).get().captureDate != nil)
    }
}
