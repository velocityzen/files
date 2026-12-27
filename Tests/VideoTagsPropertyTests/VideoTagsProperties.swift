// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Bytes
import BytesReader
import Foundation
import HegelTesting
import MediaFuzzing
import MediaSamples
import Testing

@testable import VideoTags

extension VideoTags {
    /// The tags of a file in memory
    static func read(
        _ file: [UInt8], limit: Int = ByteReader.defaultLimit
    ) -> Result<VideoTags, MediaTagsError> {
        readTags(from: ByteReader(file, limit: limit), in: formats)
    }
}

/// A text as a program writes it
enum WrittenText {
    static let any: Gen<String?> = .optional(
        .string(of: .characters("aZ7 -é日😀\n"), count: 0...14))

    /// What is read of it: nothing around it, and no text if nothing is left
    static func read(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == true ? nil : trimmed
    }
}

@Suite("Video tags properties", .hegel)
struct VideoTagsProperties {
    static let samples = Result { try MediaSamples.contents(.video) }

    /// Samples with any damage give tags or a reason, and never a crash.
    @Test(.hegel(testCases: 3_000))
    func damagedSamplesEnd() throws {
        let samples = try Self.samples.get()
        try property(reaching: Fuzzing.outcomes) { tc in
            try Fuzzing.read(samples, in: VideoTags.formats, empty: VideoTags(), tc)
        }
    }

    /// Pictures before the tags cost nothing, whatever their size: the limit is less than the
    /// smallest.
    @Test(.hegel(testCases: 20))
    func picturesAreNotRead() throws {
        try property { tc in
            var file = MovieFile()
            file.isMovieFirst = false
            let size = try tc.draw(.int(in: 100_000...3_000_000), named: "size")
            file.contents = [UInt8](repeating: 65, count: size)
            let title = file.userData(items: [MovieFile.item("©nam", [97])])
            #expect(
                VideoTags.read(file.bytes(brand: "isom", title), limit: 30_000)
                    == .success(VideoTags(title: "a")))
        }
    }
}

#endif
