import BytesReader
import Foundation
import MediaSamples
import Testing

@testable import MusicTags

@Suite("Music samples")
struct MusicSampleTests {
    private static let samples = Result { try MediaSamples.expected(.music) }

    /// What ExifTool prints, under the names it has for the tags of each format
    private static func tags(_ values: [String: String]) -> MusicTags {
        let first = { (names: [String]) in names.lazy.compactMap { values[$0] }.first }
        let number = { (names: [String]) in
            first(names).flatMap { Int($0.prefix { $0.isNumber }) }
        }
        // `3/12`, or `3 of 12` for M4A
        let total = { (names: [String]) in
            first(names).flatMap { $0.contains { !$0.isNumber } ? $0 : nil }
                .flatMap { $0.split { !$0.isNumber }.last }.flatMap { Int($0) }
        }
        let disc = ["PartOfSet", "DiscNumber", "Discnumber", "Disc", "DiskNumber"]
        return MusicTags(
            title: first(["Title"]), artist: first(["Artist", "Author"]),
            album: first(["Album", "AlbumTitle", "Product"]),
            albumArtist: first(["AlbumArtist", "Albumartist", "Band"]),
            track: number(["Track", "TrackNumber"]), trackTotal: total(["Track", "TrackNumber"]),
            disc: number(disc), discTotal: total(disc),
            year: number(["Year", "RecordingTime", "DateCreated", "ContentCreateDate", "Date"]),
            genre: first(["Genre"]), composer: first(["Composer"]))
    }

    @Test("The tags are the ones that ExifTool reads", arguments: try samples.get())
    func matchExifTool(sample: MediaSamples.Expected) throws {
        var expected = Self.tags(sample.values)
        if sample.file == "tagged/music/RIFF.wav" {
            // The chunk that ffmpeg writes the track to, which ExifTool doesn't read
            expected.track = 3
            expected.trackTotal = 12
        }
        if sample.file == "tagged/music/ASF.wma" {
            // ffmpeg writes the date under a name that ExifTool doesn't know
            expected.year = 2026
        }
        #expect(try MusicTags.read(from: sample.path).get() == expected)
    }

    @Test("Every format has a sample with tags")
    func everyFormat() throws {
        let tagged = try Self.samples.get().filter {
            $0.values["Artist"] != nil || $0.values["Author"] != nil
        }
        let extensions = Set(tagged.map { URL(filePath: $0.file).pathExtension })
        #expect(extensions == MusicTags.fileExtensions.subtracting(["aifc", "oga"]).union(["aif"]))
    }

    @Test("The extensions are those of the formats")
    func extensions() {
        #expect(
            MusicTags.fileExtensions == [
                "flac", "mp3", "ogg", "oga", "opus", "wav", "aif", "aiff", "aifc", "m4a",
                "m4b", "ape", "wv", "wma",
            ])
    }
}
