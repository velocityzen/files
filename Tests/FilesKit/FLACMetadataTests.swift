import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("FLAC metadata")
struct FLACMetadataTests {
    private static let streamInfo = (type: UInt8(0), body: Data(repeating: 7, count: 34))
    private static let padding = (type: UInt8(1), body: Data(count: 16))
    private static let audio = Data("AUDIO FRAMES".utf8)

    @Test("Vorbis comments survive encoding and reject truncated bodies")
    func vorbisComments() {
        let comments = VorbisComments(
            vendor: "encoder", fields: [(key: "TITLE", value: "Новое"), (key: "DATE", value: "")])
        #expect(VorbisComments.decode(comments.encoded) == comments)
        #expect(VorbisComments.decode(comments.encoded.dropLast()) == nil)
        #expect(VorbisComments.decode(Data()) == nil)
    }

    @Test("Finds the blocks and where the audio starts")
    func parsing() throws {
        let comments = VorbisComments(vendor: "encoder", comments: ["TITLE=One"])
        let file = flac([Self.streamInfo, (4, comments.encoded), Self.padding])

        let metadata = try FLACMetadata.parse(file, path: "a.flac").get()
        #expect(metadata.blocks.map(\.type) == [0, 4, 1])
        #expect(file[metadata.audioOffset...] == Self.audio)
        #expect(try metadata.comments(path: "a.flac").get() == comments)
    }

    @Test("Rejects files that aren't FLAC or whose blocks don't add up")
    func malformed() {
        #expect(FLACMetadata.parse(Data("RIFF....".utf8), path: "a") == .failure(.notFLAC("a")))
        // A header claiming more bytes than the file has
        #expect(
            FLACMetadata.parse(FLACMetadata.marker + Data([0x80, 0, 1, 0]), path: "a")
                == .failure(.malformed("a")))
        // STREAMINFO must come first
        #expect(
            FLACMetadata.parse(flac([Self.padding, Self.streamInfo]), path: "a")
                == .failure(.malformed("a")))
    }

    @Test("New comments keep the vendor and the block's place")
    func replacing() throws {
        let old = VorbisComments(vendor: "encoder", comments: ["TITLE=Old", "ARTIST=Gone"])
        let file = flac([Self.streamInfo, Self.padding, (4, old.encoded)])

        let metadata = try FLACMetadata.parse(file, path: "a.flac").get()
            .replacingComments(with: [(key: "TITLE", value: "New")])
        let rewritten =
            try metadata.encodedHeader(path: "a.flac").get() + file[metadata.audioOffset...]

        let reparsed = try FLACMetadata.parse(rewritten, path: "a.flac").get()
        #expect(reparsed.blocks.map(\.type) == [0, 1, 4])
        #expect(
            try reparsed.comments(path: "a.flac").get()
                == VorbisComments(vendor: "encoder", comments: ["TITLE=New"]))
        #expect(rewritten[reparsed.audioOffset...] == Self.audio)
    }

    @Test("Without a comment block, one is added right after STREAMINFO")
    func adding() throws {
        let metadata = try FLACMetadata.parse(
            flac([Self.streamInfo, Self.padding]), path: "a.flac"
        )
        .get()
        #expect(try metadata.comments(path: "a.flac").get().comments.isEmpty)

        let tagged = metadata.replacingComments(with: [(key: "TITLE", value: "One")])
        #expect(tagged.blocks.map(\.type) == [0, 4, 1])
        #expect(try tagged.comments(path: "a.flac").get().comments == ["TITLE=One"])
    }

    @Test("Padding is resized so new metadata takes the old one's bytes, when it can")
    func fitting() throws {
        let comments = VorbisComments(vendor: "encoder", comments: ["TITLE=One"])
        // Padding in the middle, as some taggers leave it
        let file = flac([Self.streamInfo, Self.padding, (4, comments.encoded)])
        let metadata = try FLACMetadata.parse(file, path: "a.flac").get()
        // The marker and the two blocks without padding
        let unpadded = 4 + (4 + 34) + (4 + comments.encoded.count)

        let exact = try #require(metadata.fitted(to: unpadded))
        #expect(exact.blocks.map(\.type) == [0, 4])
        #expect(try exact.encodedHeader(path: "a.flac").get().count == unpadded)

        // Four spare bytes are an empty padding block's header
        for spare in [4, 5, 100] {
            let fitted = try #require(metadata.fitted(to: unpadded + spare))
            #expect(fitted.blocks.map(\.type) == [0, 4, 1])
            #expect(fitted.blocks.last?.body.count == spare - 4)
            #expect(try fitted.encodedHeader(path: "a.flac").get().count == unpadded + spare)
        }
        for spare in [-1, 1, 3] {
            #expect(metadata.fitted(to: unpadded + spare) == nil)
        }

        let padded = metadata.padded(by: 10)
        #expect(padded.blocks.map(\.type) == [0, 4, 1])
        #expect(padded.blocks.last?.body == Data(count: 10))
        #expect(padded.audioOffset == metadata.audioOffset)
    }

    @Test("Reading from a file stops at the audio, and rejects files cut short or not FLAC")
    func readingFromFile() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        func read(_ data: Data) throws -> Result<FLACMetadata, FLACTagsError> {
            let path = directory.appendingPathComponent(UUID().uuidString)
                .path(percentEncoded: false)
            try data.write(to: URL(filePath: path))
            let withFile = openForReading(path).mapError(FLACTagsError.fileSystem)
            return withFile { file in
                FLACMetadata.read(from: file, path: "a.flac").flatMap { metadata in
                    // What is left to read is the audio
                    file.readData(count: 100).mapError(FLACTagsError.fileSystem)
                        .map { audio in
                            #expect(audio == Self.audio)
                            return metadata
                        }
                }
            }
        }

        let comments = VorbisComments(vendor: "encoder", comments: ["TITLE=One"])
        let file = flac([Self.streamInfo, (4, comments.encoded), Self.padding])
        #expect(try read(file) == FLACMetadata.parse(file, path: "a.flac"))

        let metadataSize = try FLACMetadata.parse(file, path: "a.flac").get().audioOffset
        // Cut inside a block header, inside a block body, and before any block
        for size in [metadataSize - 18, metadataSize - 1, 4] {
            #expect(try read(file.prefix(size)) == .failure(.malformed("a.flac")))
        }
        #expect(try read(Data("RIFF....".utf8)) == .failure(.notFLAC("a.flac")))
        #expect(try read(Data("fL".utf8)) == .failure(.notFLAC("a.flac")))
    }

    /// A FLAC file with these metadata blocks followed by fake audio
    private func flac(_ blocks: [(type: UInt8, body: Data)]) -> Data {
        let encoded = blocks.enumerated().map { index, block in
            let length = block.body.count
            let header: [UInt8] = [
                (index == blocks.count - 1 ? 0x80 : 0) | block.type,
                UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF),
            ]
            return Data(header) + block.body
        }
        return FLACMetadata.marker + encoded.reduce(Data(), +) + Self.audio
    }
}

// MARK: - Properties

/// The FLAC tag code against the format: Vorbis comments and metadata blocks round-trip,
/// anything cut short is rejected, garbage never crashes, and writing tags keeps the audio.
@Suite("FLAC metadata properties", .hegel)
struct FLACMetadataProperties {
    static let text: Gen<String> = .oneOf(
        .string(of: .characters("aZ=é "), count: 0...8),
        .string(count: 0...30)
    )

    static let comments: Gen<VorbisComments> = Hegel.zip(text, Gen.array(of: text, count: 0...6))
        .map { VorbisComments(vendor: $0, comments: $1) }

    /// Block bodies are small, except sometimes one around the sizes that need a second or
    /// third length byte
    static let body: Gen<Data> = Gen.oneOf(
        Gen.bytes(count: 0...40).map { Data($0) },
        Gen.element(of: [255, 256, 65_535, 65_536]).map { Data(count: $0) }
    )

    /// Blocks as parsing finds them: STREAMINFO first, any other types after, padding and
    /// comment blocks among them
    static let blocks: Gen<[FLACMetadata.Block]> = Hegel.zip(
        Gen.bytes(count: 34...34).map { Data($0) },
        Gen.array(
            of: Hegel.zip(
                Gen.oneOf(Gen.element(of: [UInt8(1), 4, 2, 3, 6]), Gen.integer(in: UInt8(0)...127)),
                body
            )
            .map { FLACMetadata.Block(type: $0, body: $1) },
            count: 0...5)
    )
    .map { [FLACMetadata.Block(type: 0, body: $0)] + $1 }

    static func header(_ blocks: [FLACMetadata.Block]) throws -> Data {
        try FLACMetadata(blocks: blocks, audioOffset: 0).encodedHeader(path: "a.flac").get()
    }

    /// Comments decode to the vendor and comments they were encoded from.
    @Test(.hegel(testCases: 1_000))
    func vorbisCommentsRoundTrip() throws {
        try property { tc in
            let comments = try tc.draw(Self.comments, named: "comments")
            #expect(VorbisComments.decode(comments.encoded) == comments)
        }
    }

    /// Comments cut short anywhere don't decode.
    @Test(.hegel(testCases: 1_000))
    func truncatedVorbisCommentsAreRejected() throws {
        try property { tc in
            let comments = try tc.draw(Self.comments, named: "comments")
            let encoded = comments.encoded
            let length = try tc.draw(.int(in: 0...(encoded.count - 1)), named: "length")
            #expect(VorbisComments.decode(encoded.prefix(length)) == nil)
        }
    }

    /// Valid encodings with a few bytes overwritten, cut short or followed by more: wrong
    /// lengths, huge counts and invalid UTF-8
    static let damagedComments: Gen<[UInt8]> = Hegel.zip(
        comments,
        Gen.array(of: Hegel.zip(Gen.int(in: 0...200), Gen.element(of: [UInt8(0), 1, 0x7F, 0x80, 0xFF])), count: 0...3),
        Gen.int(in: -8...4)
    )
    .map { comments, overwrites, change in
        var bytes = [UInt8](comments.encoded)
        for (position, value) in overwrites where !bytes.isEmpty {
            bytes[position % bytes.count] = value
        }
        return change < 0 ? Array(bytes.dropLast(-change)) : bytes + [UInt8](repeating: 0x41, count: change)
    }

    /// Any bytes decode to comments or to nothing, without crashing, and a decoded count is
    /// the number of comments: lengths that run past the end, huge counts and invalid UTF-8
    /// included. Bytes come from a slice that doesn't start at zero, as a block body might.
    @Test(.hegel(testCases: 2_000))
    func arbitraryBytesDecodeSafely() throws {
        try property(reaching: ["decoded", "rejected"]) { tc in
            let bytes = try tc.draw(.oneOf(.bytes(count: 0...64), Self.damagedComments), named: "bytes")
            let offset = try tc.draw(.int(in: 0...3), named: "offset")
            let data = (Data(count: offset) + Data(bytes)).dropFirst(offset)
            if let decoded = VorbisComments.decode(data) {
                let count = data.dropFirst(4 + Int(Self.littleEndian(data, at: data.startIndex))).prefix(4)
                #expect(decoded.comments.count == Int(Self.littleEndian(count, at: count.startIndex)))
                try tc.event("decoded")
            } else {
                try tc.event("rejected")
            }
        }
    }

    static func littleEndian(_ data: Data, at offset: Int) -> UInt32 {
        data[offset..<offset + 4].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * $1.offset) }
    }

    /// Encoded blocks parse back to the same blocks, with the audio starting right after them.
    @Test(.hegel(testCases: 1_000))
    func blocksRoundTrip() throws {
        try property { tc in
            let blocks = try tc.draw(Self.blocks, named: "blocks")
            let audio = try tc.draw(.bytes(count: 0...16), named: "audio")
            let header = try Self.header(blocks)
            let metadata = try #require(try? FLACMetadata.parse(header + audio, path: "a.flac").get())
            #expect(metadata.blocks == blocks)
            #expect(metadata.audioOffset == header.count)
        }
    }

    /// Metadata cut short anywhere is rejected: not FLAC inside the marker, malformed after it.
    @Test(.hegel(testCases: 1_000))
    func truncatedMetadataIsRejected() throws {
        try property { tc in
            let blocks = try tc.draw(Self.blocks, named: "blocks")
            let header = try Self.header(blocks)
            let length = try tc.draw(.int(in: 0...(header.count - 1)), named: "length")
            let expected: FLACTagsError = length < 4 ? .notFLAC("a.flac") : .malformed("a.flac")
            #expect(FLACMetadata.parse(header.prefix(length), path: "a.flac") == .failure(expected))
        }
    }

    /// Any bytes after the marker parse or fail without crashing; parsed metadata starts with
    /// STREAMINFO and its audio offset is inside the bytes.
    @Test(.hegel(testCases: 2_000))
    func arbitraryMetadataParsesSafely() throws {
        try property { tc in
            let bytes = try tc.draw(
                .oneOf(.bytes(count: 0...64), Gen.array(of: .element(of: [UInt8(0), 0x80, 0x84, 1, 0xFF]), count: 0...24)),
                named: "bytes")
            let data = FLACMetadata.marker + Data(bytes)
            if case .success(let metadata) = FLACMetadata.parse(data, path: "a.flac") {
                #expect(metadata.blocks.first?.type == 0)
                #expect(metadata.audioOffset <= data.count)
            }
        }
    }

    /// Fitted metadata takes exactly the bytes asked for and keeps every block but padding, in
    /// order, with at most one padding block, last; it fits exactly when the spare room is
    /// zero or enough for a padding block's header.
    @Test(.hegel(testCases: 1_000))
    func fittingTakesExactlyTheSize() throws {
        try property(reaching: ["fitted exactly", "padded", "did not fit"]) { tc in
            let blocks = try tc.draw(Self.blocks, named: "blocks")
            let metadata = FLACMetadata(blocks: blocks, audioOffset: 0)
            let unpadded = blocks.filter { $0.type != 1 }
            let unpaddedSize = try Self.header(unpadded).count
            let spare = try tc.draw(
                .oneOf(.element(of: [0, 1, 2, 3, 4, 5, -1, 1 << 24 + 3, 1 << 24 + 4]), .int(in: -100...10_000)),
                named: "spare")

            guard let fitted = metadata.fitted(to: unpaddedSize + spare) else {
                #expect(spare != 0 && !(4..<(4 + 1 << 24)).contains(spare))
                try tc.event("did not fit")
                return
            }
            #expect(try Self.header(fitted.blocks).count == unpaddedSize + spare)
            #expect(fitted.blocks.filter { $0.type != 1 } == unpadded)
            #expect(fitted.blocks.dropLast().allSatisfy { $0.type != 1 })
            try tc.event(fitted.blocks.last?.type == 1 ? "padded" : "fitted exactly")
        }
    }

    /// New comments replace every comment block with one, which holds the old vendor and the
    /// new fields, sits where the first one was or right after STREAMINFO, and leaves the other
    /// blocks as they were.
    @Test(.hegel(testCases: 1_000))
    func replacingCommentsKeepsEverythingElse() throws {
        try property(reaching: ["had comments", "had none"]) { tc in
            var blocks = try tc.draw(Self.blocks, named: "blocks")
            let old = try tc.draw(.optional(Self.comments), named: "old")
            if let old {
                let position = try tc.draw(.int(in: 1...blocks.count), named: "position")
                blocks.insert(FLACMetadata.Block(type: 4, body: old.encoded), at: position)
            }
            let fields = try tc.draw(.array(of: Hegel.zip(Self.text, Self.text), count: 0...5), named: "fields")
            let metadata = FLACMetadata(blocks: blocks, audioOffset: 0)
            let replaced = metadata.replacingComments(with: fields.map { (key: $0, value: $1) })

            let isComment: (FLACMetadata.Block) -> Bool = { $0.type == 4 }
            let commentBlocks = replaced.blocks.indices.filter { isComment(replaced.blocks[$0]) }
            try #require(commentBlocks.count == 1)
            let position = commentBlocks[0]
            let othersBefore = blocks.filter { !isComment($0) }
            let othersAfter = replaced.blocks.filter { !isComment($0) }
            let oldPosition = blocks.firstIndex(where: isComment)
            #expect(othersAfter == othersBefore)
            #expect(replaced.blocks.first?.type == 0)
            #expect(position == oldPosition ?? 1)

            let oldComments = blocks.first(where: isComment).flatMap { VorbisComments.decode($0.body) }
            let expected = VorbisComments(
                vendor: oldComments?.vendor ?? "", comments: fields.map { "\($0)=\($1)" })
            #expect(VorbisComments.decode(replaced.blocks[position].body) == expected)
            try tc.event(oldPosition == nil ? "had none" : "had comments")
        }
    }

    /// Tags written to a file read back as written, with the encoder's vendor kept, and the
    /// audio after the metadata unchanged, both when the new metadata fits in place and when
    /// the file has to be rewritten.
    @Test(.hegel(testCases: 200))
    func writtenTagsReadBackAndKeepTheAudio() throws {
        try property(reaching: ["written in place", "rewritten"]) { tc in
            var blocks = try tc.draw(Self.blocks, named: "blocks")
            let old = try tc.draw(.optional(Self.comments), named: "old")
            if let old {
                blocks.insert(FLACMetadata.Block(type: 4, body: old.encoded), at: 1)
            }
            let padding = try tc.draw(.oneOf(.just(0), .int(in: 0...600)), named: "padding")
            if padding > 0 {
                blocks.append(FLACMetadata.Block(type: 1, body: Data(count: padding - 1)))
            }
            let audio = Data(try tc.draw(.oneOf(.bytes(count: 0...64), Gen.just([UInt8](repeating: 0xAB, count: 300_000))), named: "audio"))
            let fields = try tc.draw(.array(of: Hegel.zip(Self.text, Self.text), count: 0...6), named: "fields")

            let directory = try TestHelpers.createTestDirectory(files: [:])
            defer { try? TestHelpers.cleanupTestDirectory(directory) }
            let path = directory.appendingPathComponent("a.flac").path(percentEncoded: false)
            let original = try Self.header(blocks) + audio
            try original.write(to: URL(filePath: path))

            try FLACTags.write(fields.map { (key: $0, value: $1) }, to: path).get()

            let written = try Data(contentsOf: URL(filePath: path))
            let metadata = try #require(try? FLACMetadata.parse(written, path: path).get())
            let isTagOrPadding: (FLACMetadata.Block) -> Bool = { [1, 4].contains($0.type) }
            let expected = VorbisComments(
                vendor: old?.vendor ?? "", comments: fields.map { "\($0)=\($1)" })
            let othersBefore = blocks.filter { !isTagOrPadding($0) }
            let othersAfter = metadata.blocks.filter { !isTagOrPadding($0) }
            #expect(written[metadata.audioOffset...] == audio)
            #expect(FLACTags.read(at: path) == .success(expected))
            #expect(othersAfter == othersBefore)
            try tc.event(written.count == original.count ? "written in place" : "rewritten")
            #expect(try TestHelpers.leftoverTempFiles(in: directory).isEmpty)
        }
    }
}
