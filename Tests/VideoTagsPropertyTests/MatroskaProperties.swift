// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Bytes
import BytesReader
import Foundation
import HegelTesting
import MediaFuzzing
import Testing

@testable import VideoTags

@Suite("Matroska properties", .hegel)
struct MatroskaProperties {
    /// The tags read back from any file: with levels or with the names that ffmpeg has, before
    /// the video or after it, and with lengths that nobody wrote.
    @Test(.hegel(testCases: 2_000))
    func tagsReadBack() throws {
        try property(
            reaching: [
                "beforeVideo", "afterVideo", "inSecondList", "levels", "names of ffmpeg",
                "unknown sizes", "title of a tag", "date", "a date before 2001",
                "a large identifier", "all tracks",
            ]
        ) { tc in
            let file = try tc.draw(MatroskaFile.any, named: "file")
            let title = try tc.draw(WrittenText.any, named: "title")
            let tagTitle = try tc.draw(WrittenText.any, named: "title of a tag")
            let show = try tc.draw(WrittenText.any, named: "show")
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
            // A track, an edition, a chapter or an attachment, with an identifier of 1 to 8
            // bytes, which can come after a target that means all of them
            let kind = Gen<Int>.element(of: [0x63C5, 0x63C9, 0x63C4, 0x63C6])
            let target = try tc.draw(kind, named: "target")
            let identifier = try tc.draw(
                .bytes(count: 1...8).filter { $0.contains { $0 != 0 } }, named: "identifier")
            let zeros = try tc.draw(.optional(.int(in: 0...8)), named: "zeros")
            let all = try zeros.map {
                element(try tc.draw(kind, named: "target of all"), [UInt8](repeating: 0, count: $0))
            }
            let ofPart = (all ?? []) + element(target, identifier)
            let tags =
                MatroskaFile.tag(level: nil, targets: ofPart, [("TITLE", "Of a part")])
                + zip(names, written).flatMap { name, value in
                    let level = name.1 == 50 && !isEpisodeGiven ? nil : name.1
                    return value.map {
                        MatroskaFile.tag(level: level, targets: all ?? [], [(name.0, $0)])
                    } ?? []
                }
                + (tagTitle.map { MatroskaFile.tag(level: 50, [("TITLE", $0)]) } ?? [])

            let expected = VideoTags(
                title: WrittenText.read(title) ?? WrittenText.read(tagTitle),
                show: WrittenText.read(show), season: season, episode: episode,
                captureDate: seconds.flatMap {
                    CaptureDate(secondsSince1970: $0 + 978_307_200)
                })
            #expect(
                VideoTags.read(file.bytes(information: information, tags: tags))
                    == .success(expected))

            try tc.event("\(file.tagsPlace)")
            try tc.event(hasLevels ? "levels" : "names of ffmpeg")
            if file.hasUnknownSizes { try tc.event("unknown sizes") }
            if identifier.count == 8, identifier[0] >= 0x80 {
                try tc.event("a large identifier")
            }
            if all != nil { try tc.event("all tracks") }
            if WrittenText.read(title) == nil, expected.title != nil {
                try tc.event("title of a tag")
            }
            if let seconds { try tc.event(seconds < 0 ? "a date before 2001" : "date") }
        }
    }

    private static let title = element(0x7BA9, [97])
    private static let show = MatroskaFile.tag(level: 70, [("TITLE", "b")])

    /// A file that ends early, at any byte of its segment, still has each description that is
    /// complete, and never a part of one.
    @Test(.hegel(testCases: 1_000))
    func cutFiles() throws {
        try property(
            reaching: [
                "both", "no title", "no show", "neither", "beforeVideo", "afterVideo",
                "inSecondList",
            ]
        ) { tc in
            let file = try tc.draw(MatroskaFile.any, named: "file")
            let bytes = file.bytes(information: Self.title, tags: Self.show)
            // The header of the file, and that of the segment
            let start = try #require(bytes.firstRange(of: big(0x1853_8067, 4))).upperBound + 8
            let information = try #require(
                bytes.firstRange(of: element(0x1549_A966, Self.title)))
            let tags = try #require(bytes.firstRange(of: element(0x1254_C367, Self.show)))
            // Often between the ends of the two, where only one of them is complete
            let ends = [information.upperBound, tags.upperBound].sorted()
            let end = try tc.draw(
                .oneOf(.int(in: start...bytes.count), .int(in: ends[0]...ends[1])), named: "end")

            // The second list is the last element
            let hasTags =
                file.tagsPlace == .inSecondList ? end == bytes.count : tags.upperBound <= end
            let expected = VideoTags(
                title: information.upperBound <= end ? "a" : nil, show: hasTags ? "b" : nil)
            #expect(VideoTags.read(Array(bytes.prefix(end))) == .success(expected))

            try tc.event("\(file.tagsPlace)")
            let kept =
                switch (expected.title, expected.show) {
                    case (nil, nil): "neither"
                    case (nil, _): "no title"
                    case (_, nil): "no show"
                    default: "both"
                }
            try tc.event(kept)
        }
    }

    /// A position that nobody updated hides only its own element, wherever it leads.
    @Test(.hegel(testCases: 1_000))
    func oldPositions() throws {
        try property(
            reaching: ["title", "show", "outside the file", "inside the file"]
        ) { tc in
            var file = MatroskaFile()
            file.tagsPlace = .afterVideo
            file.isInformationAfterVideo = true
            let video = Gen<[UInt8]>.oneOf(.bytes(count: 0...50), .just(Self.title))
            file.video = try tc.draw(video, named: "video")
            let real = file.bytes(information: Self.title, tags: Self.show)

            let isTitle = try tc.draw(.bool(), named: "is title")
            let position = try tc.draw(
                .oneOf(.int(in: 0...real.count), .int(in: 0...(1 << 48 - 1))), named: "position")
            let identifier = isTitle ? 0x1549_A966 : 0x1254_C367
            file.oldPositions = [identifier: position]
            let bytes = file.bytes(information: Self.title, tags: Self.show)
            // The position can be the correct one
            let isSame = bytes == real
            // The list names the identifier, and these four bytes look like a damaged element
            let segment = try #require(bytes.firstRange(of: big(0x1853_8067, 4))).upperBound + 8
            let isInList = bytes.dropFirst(segment + position).starts(with: big(identifier, 4))
            try tc.assume(isSame || !isInList)
            let expected = VideoTags(
                title: isTitle && !isSame ? nil : "a", show: isTitle || isSame ? "b" : nil)
            #expect(VideoTags.read(bytes) == .success(expected))

            try tc.event(isTitle ? "title" : "show")
            try tc.event(position < real.count ? "inside the file" : "outside the file")
        }
    }

    /// An element that is too long in a complete file is damage, not an early end. The other
    /// tags are then not used.
    @Test(.hegel(testCases: 500))
    func tooLongElements() throws {
        try property(reaching: ["beforeVideo", "afterVideo", "inSecondList"]) { tc in
            var file = try tc.draw(MatroskaFile.any, named: "file")
            file.hasUnknownSizes = false
            var bytes = file.bytes(information: Self.title, tags: Self.show)
            let tags = try #require(bytes.firstRange(of: element(0x1254_C367, Self.show)))
            let extra = try tc.draw(.int(in: bytes.count...(1 << 40)), named: "extra")
            let length = big(1 << 56 | (Self.show.count + extra), 8)
            bytes.replaceSubrange(tags.lowerBound + 4..<tags.lowerBound + 12, with: length)
            #expect(VideoTags.read(bytes) == .failure(.damaged))
            try tc.event("\(file.tagsPlace)")
        }
    }

    /// An element costs the same, however often a list names it. Its parts in memory count
    /// against the limit of the file.
    @Test(.hegel(testCases: 30))
    func repeatedEntries() throws {
        try property(reaching: ["afterVideo", "inSecondList"]) { tc in
            var file = MatroskaFile()
            let places: [MatroskaFile.Place] = [.afterVideo, .inSecondList]
            file.tagsPlace = try tc.draw(.element(of: places), named: "tags place")
            file.isInformationAfterVideo = true
            let count = try tc.draw(.int(in: 1_000...10_000), named: "count of empty elements")
            let empty = [[UInt8]](repeating: [0xEC, 0x80], count: count).flatMap(\.self)
            let read = { (entryCount: Int, limit: Int) in
                file.entryCount = entryCount
                return VideoTags.read(
                    file.bytes(information: Self.title, tags: Self.show + empty), limit: limit)
            }

            // An entry has seven reads of less than 64 bytes, and the lists are read whole
            let entryCount = try tc.draw(.int(in: 1...300), named: "entry count")
            let least = ByteReader.minimumCost
            let once = least * (count + 100) + 2 * empty.count
            let entries = entryCount * 3 * (7 * least + 100)
            let expected = VideoTags(title: "a", show: "b")
            #expect(read(entryCount, once + entries) == .success(expected))
            #expect(read(entryCount, least * count) == .failure(.readLimitExceeded))
            try tc.event("\(file.tagsPlace)")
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
