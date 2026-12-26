// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MediaBytes
import MediaFuzzing
import Testing

@testable import VideoTags

@Suite("Matroska properties", .hegel)
struct MatroskaProperties {
    private static let text: Gen<String?> = .optional(.element(of: ["Título", "日本", "a", ""]))

    private static func nonEmpty(_ text: String?) -> String? {
        text?.isEmpty == true ? nil : text
    }

    /// The tags read back from any file: with levels or with the names that ffmpeg has, before
    /// the video or after it, and with lengths that nobody wrote.
    @Test(.hegel(testCases: 2_000))
    func tagsReadBack() throws {
        try property(
            reaching: [
                "beforeVideo", "afterVideo", "inSecondList", "levels", "names of ffmpeg",
                "unknown sizes", "title of a tag", "date", "a date before 2001",
            ]
        ) { tc in
            let file = try tc.draw(MatroskaFile.any, named: "file")
            let title = try tc.draw(Self.text, named: "title")
            let tagTitle = try tc.draw(Self.text, named: "title of a tag")
            let show = try tc.draw(Self.text, named: "show")
            let number = Gen<Int?>.optional(.int(in: 0...300))
            let season = try tc.draw(number, named: "season")
            let episode = try tc.draw(number, named: "episode")

            // Nanoseconds since 2001, and never exactly a second
            let second = 1_000_000_000
            let seconds = try tc.draw(
                .optional(.int(in: -900_000_000...900_000_000)), named: "seconds")
            let time = seconds.map { $0 * second + 5 }
            let information =
                element(0x4D80, Array("test".utf8))
                + (title.map { element(0x7BA9, Array($0.utf8), width: 1) } ?? [])
                + (time.map { element(0x4461, big($0, 8), width: 1) } ?? [])

            let hasLevels = try tc.draw(.bool(), named: "has levels")
            let isEpisodeGiven = try tc.draw(.bool(), named: "is level of the episode given")
            let names =
                hasLevels
                ? [("TITLE", 70), ("PART_NUMBER", 60), ("PART_NUMBER", 50)]
                : [("SHOW", 50), ("Season_Number", 50), ("EPISODE_SORT", 50)]
            let written = [show, season.map(String.init), episode.map { "\($0)/12" }]
            let ofTrack = element(0x63C5, [7])
            let tags =
                MatroskaFile.tag(level: nil, targets: ofTrack, [("TITLE", "Of a track")])
                + zip(names, written).flatMap { name, value in
                    let level = name.1 == 50 && !isEpisodeGiven ? nil : name.1
                    return value.map { MatroskaFile.tag(level: level, [(name.0, $0)]) } ?? []
                }
                + (tagTitle.map { MatroskaFile.tag(level: 50, [("TITLE", $0)]) } ?? [])

            let expected = VideoTags(
                title: Self.nonEmpty(title) ?? Self.nonEmpty(tagTitle),
                show: Self.nonEmpty(show), season: season, episode: episode,
                captured: seconds.flatMap {
                    CaptureDate(secondsSince1970: $0 + 978_307_200)
                })
            #expect(
                VideoTags.read(file.bytes(information: information, tags: tags))
                    == .success(expected))

            try tc.event("\(file.tagsPlace)")
            try tc.event(hasLevels ? "levels" : "names of ffmpeg")
            if file.hasUnknownSizes { try tc.event("unknown sizes") }
            if Self.nonEmpty(title) == nil, expected.title != nil {
                try tc.event("title of a tag")
            }
            if let seconds { try tc.event(seconds < 0 ? "a date before 2001" : "date") }
        }
    }

    /// A file that was cut after its first video still has what comes before it.
    @Test(.hegel(testCases: 300))
    func cutFiles() throws {
        try property { tc in
            var file = MatroskaFile()
            file.video = try tc.draw(.bytes(count: 10...60), named: "video")
            let title = element(0x7BA9, [97])
            let bytes = file.bytes(information: title, tags: [])
            let removed = try tc.draw(.int(in: 0...(file.video.count + 5)), named: "removed")
            #expect(VideoTags.read(bytes.dropLast(removed)) == .success(VideoTags(title: "a")))
        }
    }

    /// The clusters cost nothing, whatever their size.
    @Test(.hegel(testCases: 20))
    func videoIsNotRead() throws {
        try property { tc in
            var file = MatroskaFile()
            file.tagsPlace = .afterVideo
            let size = try tc.draw(.int(in: 100_000...3_000_000), named: "size")
            file.video = [UInt8](repeating: 65, count: size)
            let tags = MatroskaFile.tag(level: nil, [("TITLE", "a")])
            #expect(
                VideoTags.read(file.bytes(information: [], tags: tags), limit: 30_000)
                    == .success(VideoTags(title: "a")))

            // Also where a list says that the video is another list
            file.tagsPlace = .inSecondList
            file.isSecondListMoved = true
            #expect(
                VideoTags.read(file.bytes(information: [], tags: tags), limit: 30_000)
                    == .success(VideoTags()))
        }
    }
}

#endif
