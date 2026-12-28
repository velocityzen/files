// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Bytes
import BytesReader
import Foundation
import HegelTesting
import MediaFuzzing
import Testing

@testable import MusicTags

@Suite("ID3 properties", .hegel)
struct ID3Properties {
    /// In version 2.2, and in 2.3 and 2.4
    private static let names: [Value.Field: (short: String, long: String)] = [
        .title: ("TT2", "TIT2"), .artist: ("TP1", "TPE1"), .album: ("TAL", "TALB"),
        .albumArtist: ("TP2", "TPE2"), .track: ("TRK", "TRCK"), .disc: ("TPA", "TPOS"),
        .genre: ("TCO", "TCON"), .composer: ("TCM", "TCOM"),
    ]

    private static func name(_ field: Value.Field, version: Int) -> String {
        guard let name = names[field] else {
            return [2: "TYE", 3: "TYER"][version] ?? "TDRC"
        }
        return version == 2 ? name.short : name.long
    }

    /// A tag without its extra zeros is what a walk over one byte after another gives.
    /// Safety. Differential, because the library searches many bytes at once.
    @Test(.hegel(testCases: 1_000))
    func zerosAfter255AreRemoved() throws {
        try property(reaching: ["removed", "255 at the end", "nothing to remove"]) { tc in
            let byte = Gen<UInt8>.oneOf(.element(of: [0, 255]), .integer(in: 0...255))
            let bytes = try tc.draw(.array(of: byte, count: 0...100), named: "bytes")

            let expected = zip([0] + bytes, bytes).filter { $0 != 255 || $1 != 0 }.map(\.1)
            #expect(bytes.span.bytes.synchronized == expected)
            // Also if the bytes are not loaded at once
            let partSize = try tc.draw(.int(in: 1...20), named: "part size")
            let section = try ByteSection(ByteReader(bytes)).synchronized(partSize: partSize).get()
            #expect(section.readAll() == .success(expected))

            try tc.event(expected.count < bytes.count ? "removed" : "nothing to remove")
            if bytes.last == 255 { try tc.event("255 at the end") }
        }
    }

    /// The text in one of the four encodings that can hold it, with what programs write after
    /// it: nothing, a zero, or a second text
    private static func encoded(_ text: String, _ tc: TestCase) throws -> [UInt8] {
        let units = { (order: (Int, Int) -> [UInt8]) in text.utf16.flatMap { order(Int($0), 2) } }
        // Some programs leave out the mark. The other order is only found by a Latin letter.
        let startsLatin = text.utf16.first.map { $0 < 0x100 } ?? true
        let encodings: [[UInt8]] =
            [
                [1, 0xFF, 0xFE] + units(little), [1, 0xFE, 0xFF] + units(big), [2] + units(big),
                [3] + Array(text.utf8), [1] + units(little),
            ] + (startsLatin ? [[1] + units(big)] : [])
            + (text.oneByteCharacters.map { [[0] + $0] } ?? [])
        let bytes = try tc.draw(.element(of: encodings), named: "encoded")
        let zero = [UInt8](repeating: 0, count: bytes[0] == 1 || bytes[0] == 2 ? 2 : 1)
        return bytes
            + (try tc.draw(.element(of: [[], zero, zero + bytes.dropFirst() + zero]), named: "end"))
    }

    private static func tag(_ values: [Value], _ tc: TestCase) throws -> ID3Tag {
        let version = try tc.draw(.int(in: 2...4), named: "version")
        // Old programs wrote the names of version 2.2 in later versions
        let isShort = try tc.draw(.bool(probability: 0.2), named: "has short names")
        let end = try tc.draw(.element(of: ["\0", " "]), named: "end of short names")
        let isOld = version > 2 && isShort
        let name = { (field: Value.Field) in
            isOld ? name(field, version: 2) + end : name(field, version: version)
        }
        let isPlain = try tc.draw(.bool(probability: 0.2), named: "has plain sizes")
        let hasPlainSizes = version == 4 && isPlain
        // Sizes in two ways are told apart by what follows a frame. A picture could look like
        // that, but text can't.
        let picture = hasPlainSizes ? .just([UInt8](repeating: 120, count: 300)) : anyBytes
        // A name that is not valid, before a frame with a valid one. It can't hide a size that is
        // written in the wrong way.
        let badNames = version == 2 ? ["tt2", "T 2", "é1"] : ["tit2", "\u{1}IT2", "é23", "TI 2"]
        let frames = try values.flatMap { value in
            let hasBadName = try tc.draw(.bool(probability: 0.15), named: "has a bad name")
            let bad = try hasBadName ? [tc.draw(.element(of: badNames), named: "bad name")] : []
            if hasBadName, !hasPlainSizes { try tc.event("bad name") }
            let hasPicture = try tc.draw(.bool(probability: 0.3), named: "has a picture")
            let before = try hasPicture ? [tc.draw(picture, named: "picture")] : []
            let pictureName = isOld ? "PIC" + end : version == 2 ? "PIC" : "APIC"
            let ignored = hasPlainSizes ? [] : bad
            return ignored.map { ID3Tag.Frame(name: $0, content: [0, 120]) }
                + before.map { ID3Tag.Frame(name: pictureName, content: $0) } + [
                    ID3Tag.Frame(
                        name: name(value.field),
                        content: try encoded(value.written, tc),
                        isGrouped: try tc.draw(.bool(probability: 0.2), named: "is grouped"),
                        hasLength: try tc.draw(.bool(probability: 0.2), named: "has length"))
                ]
        }
        let isUnsynchronized = try tc.draw(.bool(), named: "is unsynchronized")
        return ID3Tag(
            version: version, frames: frames,
            isUnsynchronized: isUnsynchronized && !hasPlainSizes,
            hasExtendedHeader: try tc.draw(.bool(probability: 0.3), named: "has extended header"),
            hasFooter: try tc.draw(.bool(probability: 0.3), named: "has footer"),
            hasPlainSizes: hasPlainSizes, padding: try tc.draw(.int(in: 0...30), named: "padding"))
    }

    private enum Container: CaseIterable, Sendable {
        case mp3, flac, ogg, ape, wav, aiff

        func file(_ tag: [UInt8]) -> [UInt8] {
            switch self {
                case .mp3: tag + sound
                case .flac: tag + FLACFile(blocks: []).bytes
                case .ogg:
                    tag
                        + OggFile(
                            codec: .opus, comments: VorbisBlock(comments: []).bytes,
                            segmentsPerPage: [255]
                        ).bytes
                case .ape: tag + Array("MAC ".utf8) + little(3_990, 2) + sound
                case .wav:
                    ChunkFile.riff("WAVE", [("fmt ", [1]), ("data", [1, 2]), ("id3 ", tag)])
                case .aiff: ChunkFile.aiff([("COMM", [1, 2, 3]), ("ID3 ", tag)])
            }
        }
    }

    /// ID3 of any version and in any encoding reads back as it was, from the start of an MP3 or
    /// another file and from a chunk of WAV and AIFF.
    @Test(.hegel(testCases: 3_000))
    func tagReadsBack() throws {
        try property(
            reaching: [
                "version 2", "version 3", "version 4", "plain sizes", "unsynchronized", "mp3",
                "flac", "ogg", "ape", "wav", "aiff", "short names",
                "bad name",
            ]
        ) { tc in
            // A genre in digits is a number, which has examples of its own
            let values = try tc.draw(Value.list, named: "values").filter { value in
                let genre = value.written.trimmingCharacters(in: .whitespaces)
                return value.field != .genre || !genre.allSatisfy(\.isASCIIDigit)
            }
            let tag = try Self.tag(values, tc)
            let container = try tc.draw(.element(of: Container.allCases), named: "container")
            #expect(MusicTags.read(container.file(tag.bytes)) == .success(MusicTags(values)))
            // The comments of a FLAC file come before a tag in front of it
            let block = VorbisBlock(comments: ["TITLE=FLAC"]).bytes
            let flac = FLACFile(blocks: [(4, block)]).bytes
            #expect(MusicTags.read(tag.bytes + flac) == .success(MusicTags(title: "FLAC")))
            // Of two tags, the first one that is not empty counts
            let second = ID3Tag(version: 3, frames: [.init(name: "TIT2", content: [0, 120])]).bytes
            #expect(MusicTags.read(tag.bytes + second + flac) == .success(MusicTags(title: "FLAC")))
            #expect(
                MusicTags.read(tag.bytes + second + sound)
                    == .success(
                        MusicTags(values) == MusicTags() ? MusicTags(title: "x") : MusicTags(values)
                    ))

            try tc.event("\(container)")
            try tc.event("version \(tag.version)")
            if tag.isUnsynchronized { try tc.event("unsynchronized") }
            if tag.hasPlainSizes { try tc.event("plain sizes") }
            let isShort = tag.frames.contains { $0.name.last == " " || $0.name.last == "\0" }
            if isShort { try tc.event("short names") }
        }
    }

    /// An unsynchronized tag with a picture that is larger than the limit for all reads.
    @Test func largeUnsynchronizedTag() {
        let text = ID3Tag.Frame(name: "TIT2", content: [1, 0xFF, 0xFE, 0x61, 0])
        let end = ID3Tag(version: 3, frames: [text], isUnsynchronized: true).bytes.dropFirst(10)
        // Each byte with the value 255 has a zero after it
        let count = ByteReader.defaultLimit
        var picture = Data(repeating: 1, count: count + count / 1_024)
        for offset in stride(from: 1_023, to: picture.count, by: 1_025) {
            picture.replaceSubrange(offset..<offset + 2, with: [255, 0])
        }
        let header = Array("APIC".utf8) + big(count, 4) + [0, 0]
        let size = header.count + picture.count + end.count
        let start = Array("ID3".utf8) + [3, 0, 0x80] + ID3Tag.synchsafe(size)
        let file = Data(start + header) + picture + Data(end + sound)
        #expect(
            readTags(in: file, formats: MusicTags.formats)
                == .success(MusicTags(title: "a")))
    }

    /// The tag at the end of an MP3 file counts only if the one at its start says nothing or is
    /// damaged. If the end says nothing either, the damage is the result.
    @Test(.hegel(testCases: 500))
    func tagAtTheEndReadsBack() throws {
        try property(
            reaching: ["none", "empty", "title", "damaged", "damaged, and nothing at the end"]
        ) { tc in
            // Of 30 bytes at most, so a longer one is cut
            let text = Gen<String>.string(of: .characters("aé ’7"), count: 0...40)
            let title = try tc.draw(text, named: "title")
            let artist = try tc.draw(text, named: "artist")
            let album = try tc.draw(text, named: "album")
            let year = try tc.draw(.optional(.int(in: 0...9999)), named: "year")
            let noYear = try tc.draw(.element(of: ["", "x"]), named: "no year")
            let latin1 = { (text: String) in text.oneByteCharacters ?? [] }
            let end = ID3v1Tag(
                title: latin1(title), artist: latin1(artist), album: latin1(album),
                year: year.map { String(format: "%04d", $0) } ?? noYear,
                track: try tc.draw(.integer(in: 0...255), named: "track"),
                genre: try tc.draw(.integer(in: 0...255), named: "genre"))
            let start = try tc.draw(
                .element(of: ["none", "empty", "title", "damaged"]), named: "start")
            let frame = ID3Tag.Frame(name: start == "empty" ? "TSSE" : "TIT2", content: [0, 120])
            var tag = start == "none" ? [] : ID3Tag(version: 3, frames: [frame]).bytes
            if start == "damaged" {
                // A size that is too large, of the tag or of its frame
                let offset = try tc.draw(.element(of: [6, 14]), named: "offset of the size")
                tag[offset] = 0x7F
            }

            let isAtEnd = try tc.draw(.bool(probability: 0.8), named: "is at the end")
            let kept = { (text: String) in
                let kept = String(text.prefix(30)).trimmingCharacters(in: .whitespaces)
                return kept.isEmpty ? nil : kept
            }
            let expected =
                start == "title"
                ? MusicTags(title: "x")
                : !isAtEnd
                    ? MusicTags()
                    : MusicTags(
                        title: kept(title), artist: kept(artist), album: kept(album),
                        track: end.track == 0 ? nil : Int(end.track), year: year == 0 ? nil : year,
                        genre: ID3Genre.name(at: Int(end.genre)))
            let hasEnd = start != "damaged" || expected != MusicTags()
            let file = tag + sound + (isAtEnd ? end.bytes : [])
            #expect(
                readTags(from: ByteReader(file), type: .mp3, in: MusicTags.formats)
                    == (hasEnd ? .success(expected) : .failure(.damaged)))
            try tc.event(hasEnd ? start : "damaged, and nothing at the end")
        }
    }
}

#endif
