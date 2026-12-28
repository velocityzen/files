import BytesReader
import Foundation
import MediaSamples
import Testing

@testable import VideoTags

@Suite("Video samples")
struct VideoSampleTests {
    private static let samples = Result { try MediaSamples.expected(.video) }

    /// What ExifTool prints, under the names it has for the tags
    private static func tags(_ values: [String: String]) -> VideoTags {
        VideoTags(
            title: values["Title"], show: values["TVShow"] ?? values["Show"],
            season: (values["TVSeason"] ?? values["SeasonNumber"]).flatMap { Int($0) },
            episode: (values["TVEpisode"] ?? values["EpisodeSort"]).flatMap { Int($0) },
            captureDate: ["CreationDate", "CreateDate", "DateTimeOriginal", "DateCreated"]
                .lazy.compactMap { values[$0] }.first.flatMap(CaptureDate.init),
            cameraMake: values["Make"], cameraModel: values["Model"])
    }

    @Test("The tags are the ones that ExifTool reads", arguments: try samples.get())
    func matchExifTool(sample: MediaSamples.Expected) throws {
        var expected = Self.tags(sample.values)
        switch sample.file {
            // ExifTool leaves the seconds out of a date with slashes
            case "exiftool/video/Pentax.avi":
                expected.captureDate = CaptureDate("2009:10:27 12:14:34")
            // ExifTool prints the title and the number of each level under one name
            case "tagged/video/Levels.mkv":
                expected.title = "Título 日本"
                expected.show = "The Show"
                (expected.season, expected.episode) = (2, 7)
            default: break
        }
        #expect(try VideoTags.read(from: sample.path).get() == expected)
    }

    @Test("The extensions are those of the formats, and each has a sample")
    func extensions() throws {
        let usual: Set = ["mp4", "m4v", "mov", "mkv", "webm", "avi"]
        #expect(VideoTags.fileExtensions.isSuperset(of: usual))
        // These files can have the same container, but they are music
        #expect(VideoTags.fileExtensions.isDisjoint(with: ["m4a", "m4b"]))
        let sampled = try Self.samples.get().map { URL(filePath: $0.file).pathExtension }
        #expect(Set(sampled) == usual)
    }
}
