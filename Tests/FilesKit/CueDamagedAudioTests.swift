#if canImport(AVFoundation)
import AVFoundation
import Foundation
import Testing

@testable import FilesKit

/// An album that is damaged or not complete must never give tracks with a gap in them.
@Suite("Cutting damaged audio")
struct CueDamagedAudioTests {
    private let album = CueCutterTests()

    @Test(
        "A file that ends before its audio does is refused",
        arguments: ["wav", "aiff", "flac"], [0.9, 0.999])
    func shortFile(fileExtension: String, part: Double) async throws {
        let results = try await cut(fileExtension) { data in
            data.prefix(Int(Double(data.count) * part))
        }
        #expect(results.errors == Array(repeating: .damagedAudio(results.source), count: 3))
        #expect(results.files.isEmpty)
    }

    @Test(
        "A WAV file without a known length is complete",
        arguments: [0x7FFF_F000, 0xFFFF_FFFF] as [UInt32])
    func unknownLength(length: UInt32) async throws {
        let results = try await cut("wav") { data in
            try Self.settingAudioLength(of: data, to: length)
        }
        #expect(results.errors.isEmpty)
        #expect(results.files.count == 3)
    }

    /// The length in the header of the audio is always the same here, so such a file once gave a
    /// last track that was too short, without an error.
    @Test(
        "A WAV file over 4 GB that ends before its audio does is refused",
        arguments: ["RF64", "BW64"], [0.6, 0.999])
    func shortLargeFile(name: String, part: Double) async throws {
        let results = try await cut("wav") { data in
            let large = try Self.large(data, name: name)
            return large.prefix(Int(Double(large.count) * part))
        }
        #expect(results.errors == Array(repeating: .damagedAudio(results.source), count: 3))
        #expect(results.files.isEmpty)
    }

    @Test("One sample that is missing in a WAV file over 4 GB is enough to refuse it")
    func oneSampleShort() async throws {
        let results = try await cut("wav") { data in
            try Self.large(data, name: "RF64").dropLast(4)
        }
        #expect(results.errors == Array(repeating: .damagedAudio(results.source), count: 3))
    }

    @Test(
        "A complete WAV file over 4 GB is cut, also if its length is not known",
        arguments: ["RF64", "BW64"], [nil, UInt64.max])
    func completeLargeFile(name: String, length: UInt64?) async throws {
        let results = try await cut("wav") { data in
            try Self.large(data, name: name, length: length)
                + Data("LIST".utf8) + Data([4, 0, 0, 0]) + Data("INFO".utf8)
        }
        #expect(results.errors.isEmpty)
        #expect(results.files.count == 3)
    }

    @Test("Bytes after the audio of a WAV file are not a problem")
    func bytesAfterAudio() async throws {
        let results = try await cut("wav") { data in
            data + Data("LIST".utf8) + Data([4, 0, 0, 0]) + Data("INFO".utf8)
        }
        #expect(results.errors.isEmpty)
    }

    /// Core Audio skips a damaged packet of a FLAC file and moves all later audio forward, so the
    /// tracks once had other samples than the album without an error.
    @Test("Tracks from a damaged FLAC file are never wrong", arguments: 0..<24)
    func damagedFLAC(seed: UInt64) async throws {
        let results = try await cut("flac") { data in
            var random = SeededGenerator(seed: seed)
            // The audio starts after the metadata. Core Audio writes about 4 KB of padding
            return Self.damaged(data, in: 9_000..<data.count, using: &random)
        }
        #expect(results.errors == Array(repeating: .damagedAudio(results.source), count: 3))
        #expect(results.files.isEmpty)
    }

    /// Core Audio stops the process if the position changes before the first read of such a file
    @Test("A damaged FLAC header never stops the program", arguments: 0..<60)
    func damagedHeader(seed: UInt64) async throws {
        let results = try await cut("flac") { data in
            var random = SeededGenerator(seed: seed)
            var data = data
            // The properties of the audio are in the bytes after the name `fLaC` and a header
            data[Int.random(in: 8..<42, using: &random)] = UInt8.random(in: 0...255, using: &random)
            return data
        }
        #expect(results.errors.count + results.files.count == 3)
    }

    @Test(
        "A damaged WavPack file is refused", .enabled(if: findFFmpeg() != nil), arguments: 0..<12)
    func damagedWavPack(seed: UInt64) async throws {
        let results = try await cut("wv") { data in
            var random = SeededGenerator(seed: seed)
            return Self.damaged(data, in: 200..<data.count, using: &random)
        }
        #expect(results.errors.count == 3)
        #expect(
            results.errors.allSatisfy {
                if case .ffmpegFailed(results.source, let reason) = $0 {
                    !reason.isEmpty
                } else {
                    false
                }
            }, "\(results.errors)")
        #expect(results.files.isEmpty)
    }

    @Test("A WavPack file that ends too early is refused", .enabled(if: findFFmpeg() != nil))
    func shortWavPack() async throws {
        let results = try await cut("wv") { data in data.prefix(data.count * 9 / 10) }
        #expect(results.errors.count == 3)
        #expect(results.files.isEmpty)
    }

    // MARK: - Helpers

    /// Writes an album, changes its bytes, and cuts it into three tracks
    private func cut(_ fileExtension: String, change: (Data) throws -> Data) async throws -> (
        errors: [CueCutError], files: [String], source: String
    ) {
        let isWavPack = fileExtension == "wv"
        let made = try album.makeAlbum(
            source: AudioFixture(
                fileExtension: isWavPack ? "wav" : fileExtension, bits: 16, sampleRate: 44_100))
        defer { try? FileManager.default.removeItem(at: made.directory) }

        var source = made.source
        var tracks = made.tracks
        if isWavPack {
            source = made.directory.appendingPathComponent("album.wv").path(percentEncoded: false)
            try album.runFFmpeg(["-i", made.source, "-c:a", "wavpack", source])
            try FileManager.default.removeItem(atPath: made.source)
            tracks = try CueSheet.parse(CueCutterTests.cue)
                .flatMap { $0.plan(cuePath: made.cuePath) }.get()
        }
        let url = URL(fileURLWithPath: source)
        try change(try Data(contentsOf: url)).write(to: url)

        let results = await album.collect(cutTracks(tracks, to: made.output))
        let errors = results.compactMap { result in
            if case .failure(let failure) = result { failure.error } else { nil }
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: made.output)) ?? []
        return (errors, files, source)
    }

    /// The bytes with 1 to 200 random bytes in one place
    private static func damaged(
        _ data: Data, in range: Range<Int>, using random: inout SeededGenerator
    ) -> Data {
        var data = data
        let count = [1, 4, 16, 200].randomElement(using: &random) ?? 1
        let start = Int.random(in: range.lowerBound..<(range.upperBound - count), using: &random)
        for index in start..<start + count {
            // Every byte changes
            data[index] ^= UInt8.random(in: 1...255, using: &random)
        }
        return data
    }

    /// The bytes of a WAV file in a format for files over 4 GB. The file itself stays small.
    ///
    /// The length of the audio is in the chunk `ds64`, and its own header has only `0xFFFFFFFF`
    private static func large(_ data: Data, name: String, length: UInt64? = nil) throws -> Data {
        let audio = try #require(data.firstRange(of: Data("data".utf8)))
        let bytes = { (value: UInt64) in withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        // The lengths of the file and of the audio, the number of samples, and an empty table
        let audioLength = length ?? UInt64(data.count - audio.upperBound - 4)
        let lengths =
            bytes(UInt64(data.count + 28)) + bytes(audioLength) + bytes(0) + Data(count: 4)
        return Data(name.utf8) + Data(repeating: 0xFF, count: 4) + Data("WAVEds64".utf8)
            + Data([28, 0, 0, 0]) + lengths
            + (try settingAudioLength(of: data, to: .max)).dropFirst(12)
    }

    /// The bytes of a WAV file with another length in the header of its audio
    private static func settingAudioLength(of data: Data, to length: UInt32) throws -> Data {
        var data = data
        let header = try #require(data.firstRange(of: Data("data".utf8)))
        data.replaceSubrange(
            header.upperBound..<header.upperBound + 4,
            with: withUnsafeBytes(of: length.littleEndian) { Data($0) })
        return data
    }
}

/// Random numbers that are the same in each run
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    /// The function SplitMix64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
#endif
