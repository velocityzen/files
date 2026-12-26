import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("File names")
struct FileNameTests {
    @Test(
        "A name splits at its last dot, unless what follows is no extension",
        arguments: [
            ("a.mp3", "a", "mp3"), ("a.b.c", "a.b", "c"), (".a.b", ".a", "b"),
            ("a.\u{301}mp3", "a", "\u{301}mp3"), (".\u{0D4E}.mp3", ".\u{0D4E}", "mp3"),
            ("a", "a", nil), ("", "", nil), (".mp3", ".mp3", nil), ("..mp3", "..mp3", nil),
            ("a.", "a.", nil), ("...", "...", nil), ("....a", "....a", nil),
            ("a.b c", "a.b c", nil),
            ("a.m\u{200E}p3", "a.m\u{200E}p3", nil),
        ] as [(String, String, String?)])
    func split(name: String, stem: String, pathExtension: String?) {
        let parts = FileName.split(name)
        #expect(Array(parts.stem.unicodeScalars) == Array(stem.unicodeScalars))
        #expect(
            parts.pathExtension.map { Array($0.unicodeScalars) }
                == pathExtension.map { Array($0.unicodeScalars) })
    }
}

@Suite("File name properties", .hegel)
struct FileNameProperties {
    /// The two parts of any name, with a dot between them, are the name.
    @Test(.hegel(testCases: 4_000))
    func aSplitLosesNothing() throws {
        try property(reaching: ["extension", "none"]) { tc in
            let text = Gen<String>.oneOf(
                .string(
                    of: .characters("a.. \u{0D4E}\u{301}\u{200D}\u{200E}\n/é😀-3"), count: 0...8),
                .string(count: 0...12))
            let name = try tc.draw(
                .oneOf(
                    text,
                    Hegel.zip(text, .string(of: .characters("aé3"), count: 1...4))
                        .map { "\($0).\($1)" }),
                named: "name")
            let parts = FileName.split(name)
            let joined = parts.stem + (parts.pathExtension.map { ".\($0)" } ?? "")
            #expect(Array(joined.unicodeScalars) == Array(name.unicodeScalars))
            try tc.event(parts.pathExtension == nil ? "none" : "extension")
        }
    }

    #if canImport(Darwin)
    /// A split finds the extension that macOS finds. Linux has no such answer to compare with,
    /// because Foundation looks for a dot by `Character` there. macOS also takes some control
    /// characters in an extension, such as U+200D, and those are not drawn here.
    @Test(.hegel(testCases: 4_000))
    func splitsAsMacOSDoes() throws {
        try property(reaching: ["extension", "none", "a letter that joins the dot"]) { tc in
            let name = try tc.draw(
                .string(
                    of: .characters("a.. \u{0D4E}\u{301}\u{200E}é😀-3"), count: 0...8
                ),
                named: "name")
            let parts = FileName.split(name)
            // For macOS, `...a` has no extension, and `....a` has one
            if !name.unicodeScalars.starts(with: "...".unicodeScalars) {
                let bridged = name as NSString
                #expect(String(parts.pathExtension ?? "") == bridged.pathExtension)
                #expect(String(parts.stem) == bridged.deletingPathExtension)
            }
            try tc.event(parts.pathExtension == nil ? "none" : "extension")
            if parts.pathExtension != nil, parts.stem.unicodeScalars.last == "\u{0D4E}" {
                try tc.event("a letter that joins the dot")
            }
        }
    }
    #endif
}
