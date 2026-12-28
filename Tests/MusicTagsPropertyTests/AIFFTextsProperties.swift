// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import BytesReader
import Foundation
import HegelTesting
import MediaFuzzing
import Testing

@testable import MusicTags

@Suite("AIFF texts properties", .hegel)
struct AIFFTextsProperties {
    /// The chunks with text of an AIFF file read back, in Mac OS Roman or in UTF-8. They count only
    /// if the file has no ID3 tag with values.
    @Test(.hegel(testCases: 500))
    func chunksReadBack() throws {
        try property(reaching: ["Mac Roman", "UTF-8", "ID3", "empty ID3"]) { tc in
            // Together, the bytes of these two groups can be valid UTF-8 of other characters
            let text = Gen<String?>.optional(
                .oneOf(
                    .string(of: .characters("a’… 7"), count: 0...12),
                    .string(of: .characters("aé 7"), count: 0...12)))
            let title = try tc.draw(text, named: "title")
            let artist = try tc.draw(text, named: "artist")
            let isMacRoman = try tc.draw(.bool(), named: "is Mac Roman")
            let texts = [("NAME", title), ("ANNO", "a note"), ("AUTH", artist)]
                .compactMap { name, text in
                    text.map { text in
                        let roman = isMacRoman ? text.data(using: .macOSRoman) : nil
                        return (name, roman.map(Array.init) ?? Array(text.utf8))
                    }
                }
            let frame = try tc.draw(
                .optional(.element(of: ["TIT2", "TSSE"])), named: "frame of the ID3 tag")
            let id3 = frame.map { name in
                ID3Tag(version: 3, frames: [.init(name: name, content: [0, 120])]).bytes
            }
            let isFirst = try tc.draw(.bool(), named: "is ID3 first")
            let tag = id3.map { [("ID3 ", $0)] } ?? []

            let kept = { (text: String?) in
                let kept = text?.trimmingCharacters(in: .whitespaces)
                return kept?.isEmpty == true ? nil : kept
            }
            let expected =
                frame == "TIT2"
                ? MusicTags(title: "x") : MusicTags(title: kept(title), artist: kept(artist))
            #expect(
                MusicTags.read(ChunkFile.aiff(isFirst ? tag + texts : texts + tag))
                    == .success(expected))
            try tc.event(isMacRoman ? "Mac Roman" : "UTF-8")
            if frame != nil { try tc.event(frame == "TIT2" ? "ID3" : "empty ID3") }
        }
    }
}

#endif
