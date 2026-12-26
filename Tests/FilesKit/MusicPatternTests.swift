import Foundation
import MediaSamples
import Testing

@testable import FilesKit
@testable import files

@Suite("Patterns for music")
struct MusicPatternTests {
    /// Samples with the same tags in every format: track 3 of disc 2 of `An Album`
    private static let album = Result {
        try [
            "FLAC.flac", "ID3v24.mp3", "Opus.opus", "Vorbis.ogg", "AIFF.aiff", "RIFF.wav",
        ]
        .reduce(into: [String: Data]()) { files, name in
            let path = MediaSamples.path(name, .music, .tagged)
            files["Downloads/\(name)"] = try Data(contentsOf: URL(filePath: path))
        }
    }

    private static func copy(
        _ arguments: [String], to right: [String: Data] = [:]
    ) async throws -> (files: Set<String>, again: String) {
        let photo = Photo(date: "2026:03:04 05:06:07").data
        return try await Sides.with(
            left: album.get().merging(["Downloads/cover.jpg": photo]) { $1 }, right: right
        ) { sides in
            let run = { (arguments: [String]) in
                try TestHelpers.runFiles(
                    [arguments[0], sides.leftPath, sides.rightPath] + arguments.dropFirst(),
                    in: sides.left)
            }
            #expect(try run(["cp"] + arguments).status == 0)
            let files = try Set(TestHelpers.contents(of: sides.right).keys)
            let again = try run(["cp", "--verbose", "--dry-run"] + arguments).stdout
            let output = String(decoding: again, as: UTF8.self)
            return (files.subtracting([".files"]), output)
        }
    }

    @Test("An album of any format goes to the folders of its tags, and a second copy does nothing")
    func album() async throws {
        let pattern = "{album_artist|artist}/{album} ({year})/{disc}-{track} {title}"
        let folder = "Album Artist/An Album (2026)/2-03 Título 日本."
        // The tags of WAV have no album artist and no disc
        let result = try await Self.copy([
            "--music-path", pattern.replacing("{disc}", with: "{disc|\"2\"}"),
        ])
        #expect(
            result.files
                == Set(["flac", "mp3", "opus", "ogg", "aiff"].map { folder + $0 })
                .union([
                    "The Artist/An Album (2026)/2-03 Título 日本.wav",
                    // No pattern is set for images
                    "Downloads/cover.jpg",
                ]))
        #expect(!result.again.contains("Copy ("))
    }

    @Test("Filters show the disc where there are several, and a second copy does nothing")
    func filters() async throws {
        let result = try await Self.copy([
            "--music-path", "{file}/{disc:gt(1)-}{track:pad(3)}",
        ])
        #expect(
            result.files == [
                "FLAC/2-003.flac", "ID3v24/2-003.mp3", "Opus/2-003.opus", "Vorbis/2-003.ogg",
                // WAV has no tag for the disc
                "AIFF/2-003.aiff", "RIFF/003.wav", "Downloads/cover.jpg",
            ])
        #expect(!result.again.contains("Copy ("))
    }

    @Test("Music and images each follow their own key in .files")
    func keys() async throws {
        let config = """
            imagePath = Photos/{year}/{file}
            musicPath = Music/{genre}/{file}
            """
        let result = try await Self.copy([], to: [".files": Data(config.utf8)])
        #expect(result.files.contains("Photos/2026/cover.jpg"))
        #expect(result.files.contains("Music/Jazz/FLAC.flac"))
        #expect(result.files.allSatisfy { !$0.hasPrefix("Downloads/") })
    }
}
