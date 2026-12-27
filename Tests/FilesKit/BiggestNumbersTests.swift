import Foundation
import HegelTesting
import MusicTags
import Testing
import VideoTags

@testable import FilesKit

@Suite("Numbers of files that belong together")
struct BiggestNumbersTests {
    /// Copies the songs, and gives the paths of the copies and of what a second copy would do
    private func copy(
        _ songs: [String: Song], by pattern: String
    ) async throws -> (paths: Set<String>, again: [OperationResult]) {
        let patterns = PathPatterns([try PathPattern.parse(pattern, for: .music).get()])
        return try await Sides.with(left: songs.mapValues(\.data)) { sides in
            _ = await sides.sync(patterns)
            let paths = try Set(TestHelpers.contents(of: sides.right).keys)
            #expect(try await sides.compare(patterns).onlyInLeft.isEmpty)
            return (paths, await sides.sync(patterns, dryRun: true))
        }
    }

    @Test("Without totals in the tags, the other files say how many discs and tracks there are")
    func wholeCopy() async throws {
        // More files than are read at once, and one file that decides for each album
        var songs = [
            "long/last.flac": Song(album: "Long", track: 100, disc: 1),
            "set/last.flac": Song(album: "Set", track: 1, disc: 2),
        ]
        var expected: Set = ["Long/100.flac", "Set/2-01.flac"]
        for track in 1...60 {
            songs["long/\(track).flac"] = Song(album: "Long", track: track, disc: 1)
            songs["set/\(track).flac"] = Song(album: "Set", track: track, disc: 1)
            expected.insert(String(format: "Long/%03d.flac", track))
            expected.insert(String(format: "Set/1-%02d.flac", track))
        }
        let result = try await copy(songs, by: "{album}/{disc:gt(1)-}{track}")
        #expect(result.paths == expected)
        #expect(result.again.isEmpty)
    }

    @Test("Albums with one name are apart if they are by others, or are in other places")
    func sameName() async throws {
        let songs = [
            // One album in a folder for each disc, by nobody
            "x/CD1/1.flac": Song(album: "Hits", track: 1, disc: 1),
            "x/CD2/1.flac": Song(album: "Hits", track: 1, disc: 2),
            "y/Hits/1.flac": Song(album: "Hits", track: 2, disc: 1),
            // Two artists in one folder
            "z/1.flac": Song(album: "Hits", albumArtist: "P", track: 3, disc: 1),
            "z/2.flac": Song(album: "Hits", albumArtist: "Q", track: 4, disc: 1),
            // An album is one, wherever its files are
            "elsewhere/deep/2.flac": Song(album: "Hits", albumArtist: "Q", track: 4, disc: 2),
        ]
        let result = try await copy(songs, by: "{disc:gt(1)-}{track}")
        #expect(
            result.paths == [
                "1-01.flac", "2-01.flac", "02.flac", "03.flac", "1-04.flac", "2-04.flac",
            ])
    }

    @Test("A condition looks at the other files, also if each number has its own digits")
    func onlyCondition() async throws {
        let songs = [
            "1.flac": Song(album: "A", track: 1, disc: 1),
            "2.flac": Song(album: "A", track: 1, disc: 2),
            "3.flac": Song(album: "B", track: 2, disc: 1),
        ]
        let result = try await copy(songs, by: "{disc:pad(2):gt(1)-}{track:pad(1)}")
        #expect(result.paths == ["01-1.flac", "02-1.flac", "2.flac"])
    }

    @Test("Songs with no album count with the others of their folder")
    func noAlbum() async throws {
        let songs = [
            "a/1.flac": Song(track: 1), "a/2.flac": Song(track: 100), "b/1.flac": Song(track: 2),
        ]
        #expect(try await copy(songs, by: "{track}").paths == ["001.flac", "100.flac", "02.flac"])
        // An own number of digits needs no other file
        #expect(
            try await copy(songs, by: "{track:pad(1)}").paths == ["1.flac", "100.flac", "2.flac"])
    }

    @Test("Episodes get as many digits as the show needs, whatever the season")
    func shows() throws {
        let pattern = try PathPattern.parse("{season}x{episode}", for: .video).get()
        let files = [("S", 1, 7), ("S", 2, 100), ("T", 1, 8)].map { show, season, episode in
            MediaFile(
                name: "a.mp4", modificationDate: nil,
                tags: .video(VideoTags(show: show, season: season, episode: episode)))
        }
        #expect(
            files.countedTogether().map { pattern.path(for: $0) }
                == [.success("01x007.mp4"), .success("02x100.mp4"), .success("01x08.mp4")])
    }
}

@Suite("Numbers of files that belong together, for any files", .hegel)
struct BiggestNumbersProperties {
    private static let songs: Gen<MediaFile> = Gen { tc in
        let number = Gen<Int>.oneOf(.int(in: 1...3), .int(in: 1...1200))
        let folder = try tc.draw(.element(of: ["", "a/", "a/CD1/", "a/CD2/", "b/c/"]))
        return MediaFile(
            name: "x.mp3", modificationDate: nil,
            tags: .music(
                MusicTags(
                    album: try tc.draw(.optional(.element(of: ["A", "B"]))),
                    albumArtist: try tc.draw(.optional(.element(of: ["P", "Q"]))),
                    track: try tc.draw(.optional(number)),
                    trackTotal: try tc.draw(.optional(number)),
                    disc: try tc.draw(.optional(number)),
                    discTotal: try tc.draw(.optional(number)))),
            path: folder + "x.mp3")
    }

    private static let videos: Gen<MediaFile> = Gen { tc in
        // Season 0 has the specials of a show
        let number = Gen<Int>.oneOf(.int(in: 0...3), .int(in: 0...1200))
        let folder = try tc.draw(.element(of: ["", "a/", "a/S1/", "a/S2/"]))
        return MediaFile(
            name: "x.mp4", modificationDate: nil,
            tags: .video(
                VideoTags(
                    show: try tc.draw(.optional(.element(of: ["A", "B"]))),
                    season: try tc.draw(.optional(number)),
                    episode: try tc.draw(.optional(number)))),
            path: folder + "x.mp4")
    }

    private static func belong(_ one: MediaFile, _ other: MediaFile) -> Bool {
        let folders = [one, other].map { $0.path.split(separator: "/").dropLast() }
        switch (one.tags, other.tags) {
            case (.music(let first), .music(let second)) where first.album == second.album:
                guard first.album != nil else {
                    return folders[0] == folders[1]
                }
                return first.albumArtist == second.albumArtist
                    && (first.albumArtist != nil
                        || folders[0].dropLast() == folders[1].dropLast())
            case (.video(let first), .video(let second)) where first.show == second.show:
                return first.show != nil || folders[0] == folders[1]
            default: return false
        }
    }

    private static func biggest(_ numbers: [Int?]) -> Int? {
        numbers.compactMap(\.self).max()
    }

    /// Each file gets the numbers that a slow search through all the others finds. Nothing else
    /// about it changes, and the order of the files does not count.
    @Test(.hegel(testCases: 1_000))
    func everyFileHasTheBiggest() throws {
        try property(reaching: [
            "disc from another file", "track from another file", "season from another file",
            "episode from another file", "alone",
        ]) { tc in
            let files = try tc.draw(
                .array(of: .oneOf(Self.songs, Self.videos), count: 0...10), named: "files")
            let counted = files.countedTogether()
            #expect(counted.map(\.tags) == files.map(\.tags))
            #expect(counted.map(\.path) == files.map(\.path))
            #expect(Array(files.reversed().countedTogether().reversed()) == counted)
            // What is counted once stays as it is
            #expect(counted.countedTogether() == counted)

            for (file, result) in zip(files, counted) {
                let together = files.filter { Self.belong(file, $0) }.map(\.tags)
                if together.count == 1 { try tc.event("alone") }
                // Only the numbers that its own kind has count for a file
                switch file.tags {
                    case .image: break
                    case .music:
                        let songs = together.compactMap { tags in
                            if case .music(let music) = tags { music } else { nil }
                        }
                        let disc = Self.biggest(songs.flatMap { [$0.disc, $0.discTotal] })
                        let track = Self.biggest(songs.flatMap { [$0.track, $0.trackTotal] })
                        #expect(result.biggest.disc == disc)
                        #expect(result.biggest.track == track)
                        if disc != file.biggest.disc { try tc.event("disc from another file") }
                        if track != file.biggest.track { try tc.event("track from another file") }
                    case .video:
                        let videos = together.compactMap { tags in
                            if case .video(let video) = tags { video } else { nil }
                        }
                        let season = Self.biggest(videos.map(\.season))
                        let episode = Self.biggest(videos.map(\.episode))
                        #expect(result.biggest.season == season)
                        #expect(result.biggest.episode == episode)
                        if season != file.biggest.season {
                            try tc.event("season from another file")
                        }
                        if episode != file.biggest.episode {
                            try tc.event("episode from another file")
                        }
                }
            }
        }
    }
}
