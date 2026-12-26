import Foundation
import MediaSamples
import Testing

@testable import FilesKit
@testable import files

@Suite("files tags")
struct TagsCommandTests {
    private struct Entry: Decodable, Equatable {
        let path: String
        var tags: [String: String]?
        var newPath: String?
        var missingTags: [String]?
        var error: String?
    }

    private static let photo = sample("CanonRaw.cr3", .raw, .exiftool)
    private static let song = sample("FLAC.flac", .music, .tagged)

    private static func sample(
        _ name: String, _ kind: MediaSamples.Kind, _ origin: MediaSamples.Origin
    ) -> Result<Data, any Error> {
        Result { try Data(contentsOf: URL(filePath: MediaSamples.path(name, kind, origin))) }
    }

    /// Runs the command in a folder with these files, all changed on the same day
    private func run(_ arguments: [String], files: [String: Data]) async throws -> (
        status: Int32, output: String, errors: String
    ) {
        try await Sides.with(left: files, right: [:]) { sides in
            for name in files.keys {
                try FileManager.default.setAttributes(
                    [.modificationDate: Date(timeIntervalSince1970: 86_400)],
                    ofItemAtPath: sides.left.appending(path: name).path(percentEncoded: false))
            }
            let result = try TestHelpers.runFiles(["tags"] + arguments, in: sides.left)
            return (result.status, String(decoding: result.stdout, as: UTF8.self), result.stderr)
        }
    }

    @Test("Each tag with a value is printed by its name in a pattern, and then the new path")
    func text() async throws {
        let result = try await run(
            ["a.cr3", "--pattern", "{year}/{month}/{file}"], files: ["a.cr3": Self.photo.get()])
        #expect(result.status == 0)
        #expect(
            result.output == """
                a.cr3
                  year: 2018
                  month: 02
                  day: 21
                  hour: 12
                  minute: 08
                  second: 56
                  make: Canon
                  camera: Canon EOS M50
                  lens: EF-M15-45mm f/3.5-6.3 IS STM
                  file: a
                  modified_year: 1970
                  modified_month: 01
                  modified_day: 02
                  new path: 2018/02/a.cr3

                """)
    }

    @Test("The path is the one that a copy gets")
    func samePathAsCopy() async throws {
        let pattern = "{album_artist|artist}/{album}/{track} {title}"
        let shown = try await run(
            ["a.flac", "--pattern", pattern], files: ["a.flac": Self.song.get()])
        try await Sides.with(left: ["a.flac": Self.song.get()], right: [:]) { sides in
            let copy = try TestHelpers.runFiles(
                ["cp", sides.leftPath, sides.rightPath, "--music-path", pattern], in: sides.left)
            #expect(copy.status == 0)
            let path = try #require(try TestHelpers.contents(of: sides.right).keys.first)
            #expect(shown.output.hasSuffix("  new path: \(path)\n"))
        }
    }

    @Test("The files count together, also with a file between them that can't be read")
    func countedTogether() async throws {
        let files = [
            "a.flac": Song(album: "A", track: 3, disc: 1).data, "b.flac": Data("no".utf8),
            "c.flac": Song(album: "A", track: 100, disc: 2).data,
            "d.flac": Song(album: "B", track: 4, disc: 1).data,
        ]
        let arguments = files.keys.sorted() + ["--pattern", "{disc:gt(1)-}{track}"]
        let text = try await run(arguments, files: files)
        #expect(text.status == 1)
        let lines = text.output.split(separator: "\n").filter { $0.hasPrefix("  new path: ") }
        #expect(
            lines == [
                "  new path: 1-003.flac", "  new path: 2-100.flac", "  new path: 04.flac",
            ])

        let json = try await run(arguments + ["--format", "json"], files: files)
        let entries = try JSONDecoder().decode([Entry].self, from: Data(json.output.utf8))
        #expect(entries.map(\.newPath) == ["1-003.flac", nil, "2-100.flac", "04.flac"])
    }

    @Test("A tag without a value is named, and that is no failure")
    func missingTag() async throws {
        let files = try ["a.flac": Self.song.get(), "b.jpg": Data([0xFF, 0xD8, 0xFF, 0xD9])]
        let text = try await run(["b.jpg", "--pattern", "{camera|make} {day}"], files: files)
        #expect(text.status == 0)
        #expect(text.output.hasSuffix("  no new path: no value for {camera|make}, {day}\n"))

        let json = try await run(
            ["b.jpg", "--pattern", "{camera|make} {day}", "--format", "json"], files: files)
        #expect(json.status == 0)
        let entry = try JSONDecoder().decode([Entry].self, from: Data(json.output.utf8)).first
        #expect(entry?.missingTags == ["camera|make", "day"])
        #expect(entry?.newPath == nil)
    }

    @Test("A file that can't be read is reported in its place, and the others follow")
    func damagedFile() async throws {
        let song = try Self.song.get()
        let files = ["a.flac": song, "b.flac": song.prefix(60), "c.txt": song]
        let names = ["b.flac", "missing.flac", "c.txt", "a.flac"]

        let text = try await run(names, files: files)
        #expect(text.status == 1)
        #expect(
            text.output.hasPrefix(
                """
                b.flac
                  Error: its tags are damaged
                missing.flac
                  Error: it could not be read: no such file or directory
                c.txt
                  Error: it is not an image, music or video file that Files reads
                a.flac
                  title: Título 日本

                """))

        let json = try await run(names + ["--format", "json"], files: files)
        #expect(json.status == 1)
        let entries = try JSONDecoder().decode([Entry].self, from: Data(json.output.utf8))
        #expect(entries.map(\.path) == names)
        #expect(entries.map { $0.error != nil } == [true, true, true, false])
        #expect(entries.last?.tags?["album_artist"] == "Album Artist")
        #expect(entries.last?.tags?["track"] == "03")
    }

    @Test("A pattern is checked for the kinds of the files, before any file is read")
    func invalidPattern() async throws {
        let files = try ["a.flac": Self.song.get(), "b.cr3": Self.photo.get()]
        let pattern = "{artist}/{file}"
        #expect(try await run(["a.flac", "--pattern", pattern], files: files).status == 0)

        let result = try await run(["a.flac", "b.cr3", "--pattern", pattern], files: files)
        #expect(result.status == 2)
        #expect(result.output.isEmpty)
        #expect(
            result.errors.hasPrefix(
                "Error: --pattern is not a valid pattern for image files: unknown tag {artist}."))
    }

    @Test("The text of a tag can't give orders to the terminal")
    func controlCharacters() async throws {
        var song = try Self.song.get()
        let artist = try #require(song.range(of: Data("The Artist".utf8)))
        song.replaceSubrange(artist, with: Data("The\u{1B}[2J\nno".utf8))
        let result = try await run(["a.flac"], files: ["a.flac": song])
        #expect(result.output.contains("  artist: The [2J no\n"))
    }
}
