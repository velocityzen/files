// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import Foundation
import HegelTesting
import MediaFuzzing
import Testing

@testable import VideoTags

@Suite("AVI properties", .hegel)
struct AVIProperties {
    /// A date and one of the two ways to write it, or something that is no date
    private static let date: Gen<(written: String, date: CaptureDate?)?> = Gen { tc in
        guard try tc.draw(.bool(probability: 0.7)) else {
            return try tc.draw(
                .element(of: [nil, ("2003", nil), ("Mon Mar 2003", nil), ("", nil)]))
        }
        let seconds = try tc.draw(.int(in: 1...4_000_000_000))
        // `date` in C prints the last form
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = try tc.draw(
            .element(of: [
                "yyyy/MM/dd HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "EEE MMM dd HH:mm:ss yyyy",
                "EEE MMM d HH:mm:ss yyyy",
            ]))
        let text = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
        let isUpper = try tc.draw(.bool())
        return (isUpper ? text.uppercased() : text, CaptureDate(secondsSince1970: seconds))
    }

    /// The title and the date read back, and the date of the camera goes before the other one.
    @Test(.hegel(testCases: 1_500))
    func tagsReadBack() throws {
        try property(reaching: ["date of the camera", "date of the file", "no date", "cut"]) { tc in
            let recorded = try tc.draw(Self.date, named: "recorded")
            let created = try tc.draw(Self.date, named: "created")
            let title = try tc.draw(WrittenText.any, named: "title")
            let ends: [[UInt8]] = [[], [0], [10, 0]]
            let end = try tc.draw(.element(of: ends), named: "end")
            let value = { (name: String, text: String?) -> [(String, [UInt8])] in
                text.map { [(name, Array($0.utf8) + end)] } ?? []
            }
            let header = ChunkFile.list(
                "hdrl",
                [("avih", [1, 2, 3, 4]), ("LIST", ChunkFile.list("strl", [("strh", [1])]))]
                    + value("IDIT", recorded?.written))
            let info = ChunkFile.list(
                "INFO", value("ICRD", created?.written) + [("ISFT", [65])] + value("INAM", title))
            let video = try tc.draw(.bytes(count: 1...40), named: "video")
            let file = ChunkFile.riff(
                "AVI ",
                [
                    ("LIST", header), ("LIST", info),
                    ("LIST", ChunkFile.list("movi", [("00dc", video)])),
                ])

            // A camera that ran out of power wrote no lengths at the end
            let removed = try tc.draw(.int(in: 0...video.count), named: "removed")
            let expected = VideoTags(
                title: WrittenText.read(title), captureDate: recorded?.date ?? created?.date)
            #expect(VideoTags.read(file.dropLast(removed)) == .success(expected))

            if removed > 0 { try tc.event("cut") }
            try tc.event(
                recorded?.date != nil
                    ? "date of the camera" : created?.date != nil ? "date of the file" : "no date")
        }
    }
}

#endif
