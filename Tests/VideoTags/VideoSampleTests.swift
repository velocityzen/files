import Foundation
import MediaBytes
import MediaSamples
import Testing

@testable import VideoTags

@Suite("Video samples")
struct VideoSampleTests {
    private static let samples = Result { try MediaSamples.expected(.video) }

    /// What ExifTool prints, under the names it has for the tags
    private static func tags(_ values: [String: String]) -> VideoTags {
        VideoTags(
            title: values["Title"], show: values["TVShow"],
            season: values["TVSeason"].flatMap { Int($0) },
            episode: values["TVEpisode"].flatMap { Int($0) },
            captured: (values["CreationDate"] ?? values["CreateDate"]).flatMap(CaptureDate.init),
            make: values["Make"], camera: values["Model"])
    }

    @Test("The tags are the ones that ExifTool reads", arguments: try samples.get())
    func matchExifTool(sample: MediaSamples.Expected) throws {
        #expect(try VideoTags.read(from: sample.path).get() == Self.tags(sample.values))
    }

    @Test("The extensions are those of the formats, and each has a sample")
    func extensions() throws {
        #expect(VideoTags.fileExtensions == ["mp4", "m4v", "mov"])
        let sampled = try Self.samples.get().map { URL(filePath: $0.file).pathExtension }
        #expect(Set(sampled) == VideoTags.fileExtensions)
    }
}
