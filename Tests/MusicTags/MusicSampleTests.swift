import Foundation
import MediaBytes
import MediaSamples
import Testing

@testable import MusicTags

@Suite("Music samples")
struct MusicSampleTests {
    /// The samples whose format has a reader
    private static let samples = Result {
        try MediaSamples.expected(.music).filter {
            MusicTags.fileExtensions.contains(URL(filePath: $0.file).pathExtension)
        }
    }

    /// What ExifTool prints, under the names it has for the tags of each format
    private static func tags(_ values: [String: String]) -> MusicTags {
        let first = { (names: [String]) in names.lazy.compactMap { values[$0] }.first }
        let number = { (names: [String]) in
            first(names).flatMap { Int($0.prefix { $0.isNumber }) }
        }
        return MusicTags(
            title: first(["Title"]), artist: first(["Artist"]), album: first(["Album", "Product"]),
            albumArtist: first(["AlbumArtist", "Albumartist", "Band"]),
            track: number(["Track", "TrackNumber"]),
            disc: number(["PartOfSet", "DiscNumber", "Discnumber"]),
            year: number(["Year", "RecordingTime", "DateCreated", "ContentCreateDate", "Date"]),
            genre: first(["Genre"]), composer: first(["Composer"]))
    }

    @Test("The tags are the ones that ExifTool reads", arguments: try samples.get())
    func matchExifTool(sample: MediaSamples.Expected) throws {
        var expected = Self.tags(sample.values)
        if sample.file == "tagged/music/RIFF.wav" {
            // The chunk that ffmpeg writes the track to, which ExifTool doesn't read
            expected.track = 3
        }
        #expect(try MusicTags.read(from: sample.path).get() == expected)
    }

    @Test("Every format has a sample with tags")
    func everyFormat() throws {
        let tagged = try Self.samples.get().filter { $0.values["Artist"] != nil }
        let extensions = Set(tagged.map { URL(filePath: $0.file).pathExtension })
        #expect(extensions == ["aif", "aiff", "flac", "mp3", "ogg", "opus", "wav"])
    }

    @Test("The extensions are those of the formats")
    func extensions() {
        #expect(
            MusicTags.fileExtensions == [
                "flac", "mp3", "ogg", "oga", "opus", "wav", "aif", "aiff", "aifc",
            ])
    }
}
