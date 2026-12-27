import Foundation
import HegelTesting
import Testing

@testable import FilesKit
@testable import files

@Suite("Problems in .files")
struct SettingErrorTests {
    /// The problems of a `.files` with this text, without the ones of patterns
    private static func problems(_ text: String) async throws -> [SettingError] {
        try await Sides.with(left: [".files": Data(text.utf8)]) { sides in
            let config = await Config.read(from: sides.leftPath + "/.files")
            return ((config?.errors ?? []) + (config?.warnings ?? [])).sortedByLine()
        }
    }

    @Test(
        "A line that sets nothing says why, and only one that looks like a pattern stops a command",
        arguments: [
            ("deletons = true", "unknown setting `deletons`. Did you mean `deletions`?", false),
            (
                "color = red",
                "unknown setting `color`. The settings are matchPrecision, sizeTolerance, "
                    + "concurrentReads, recursive, deletions, showMoreRight, dryRun, verbose, "
                    + "format, twoWay, conflictResolution, noIgnore, imagePath, musicPath, videoPath",
                false
            ),
            ("dryRun = ture", "`ture` is not a value for `dryRun`. Write true or false", false),
            ("dryRun =", "`dryRun` has no value. After `dryRun =`, write true or false", false),
            (
                "matchPrecision = 80%",
                "`80%` is not a value for `matchPrecision`. Write a number from 0.0 to 1.0", false
            ),
            (
                "concurrentReads = 0",
                "`0` is not a value for `concurrentReads`. Write a whole number, 1 or more", false
            ),
            (
                "format = xml", "`xml` is not a value for `format`. Write text, json or summary",
                false
            ),
            (
                "verbose # yes",
                "`verbose` has no value. After `verbose =`, write true or false", false
            ),
            (
                "verbose: true",
                "`verbose: true` sets nothing. Write `key = value`, or a `#` before a comment",
                false
            ),
            (
                "musicpath = {artist}", "unknown setting `musicpath`. Did you mean `musicPath`?",
                true
            ),
            (
                "musicPath {artist}",
                "`musicPath {artist}` sets nothing. Write `key = value`, or a `#` before a comment",
                true
            ),
        ])
    func lines(line: String, message: String, stops: Bool) async throws {
        let problems = try await Self.problems("# first\r\n\r\ntwoWay = no\r\n\(line)\r\n")
        #expect(problems.map(\.message) == [message])
        #expect(problems.map(\.line) == [4])
        #expect(problems.map(\.isFatal) == [stops])
        #expect(
            problems.first?.localizedDescription.hasSuffix(".files, line 4: \(message)") == true)
    }

    @Test(
        "A name that is a little wrong gets the right one, and another word gets none",
        arguments: [
            ("titel", "title"), ("yaer", "year"), ("Album", "album"),
            ("albumArtist", "album_artist"),
            ("disk", "disc"), ("tracks", "track"), ("trackno", "track"), ("date", nil),
            ("name", nil), ("", nil), ("x", nil),
        ] as [(String, String?)])
    func misspelled(name: String, meant: String?) {
        #expect(name.misspelled(oneOf: PathTag.tags(of: .music).map(\.rawValue)) == meant)
    }

    @Test("A tag of other files says whose it is")
    func tagOfOthers() throws {
        let message = { (pattern: String) in
            switch PathPattern.parse(pattern, for: .music) {
                case .success: ""
                case .failure(let error): error.localizedDescription
            }
        }
        #expect(
            message("{season}").hasPrefix(
                "unknown tag {season}. It is a tag of videos. The music tags are title, artist,"))
        #expect(message("{month}").contains("It is a tag of images and videos. The music tags"))
        #expect(message("{number}").hasPrefix("unknown tag {number}. The music tags are title,"))
        #expect(message("{titel}") == "unknown tag {titel}. Did you mean {title}? (character 2)")
    }

    @Test("The mark is under the wrong character, also after wide ones and ones that take no place")
    func mark() throws {
        for (pattern, before) in [
            ("{artist}/{x}", 10), ("日本/{x}", 6), ("e\u{301}/{x}", 3), ("a\t/{x}", 4), ("a/", 1),
        ] {
            guard case .failure(let error) = PathPattern.parse(pattern, for: .music) else {
                Issue.record("\(pattern) has no mistake")
                continue
            }
            let lines = OutputFormatter.excerpt(of: pattern, at: error)
            #expect(lines.last == String(repeating: " ", count: before) + "^", "\(pattern)")
        }
        let escape = "\u{1B}[2J{x}"
        if case .failure(let error) = PathPattern.parse(escape, for: .music) {
            #expect(OutputFormatter.excerpt(of: escape, at: error).first == " [2J{x}")
        }
    }

    @Test(
        "A command names all the problems at once, and changes nothing", arguments: ["cp", "sync"])
    func allAtOnce(command: String) async throws {
        let text = """
            deletons = true
            musicPath = {titel}
            videopath = {show}
            imagePath = {year}/
            """
        let result = try await PatternSettingsTests.run([command], right: text)
        #expect(result.status == 2)
        #expect(result.right.isEmpty)
        let lines = result.stderr.split(separator: "\n").compactMap { line in
            line.firstRange(of: ".files, line ").map { line[$0.upperBound...].prefix(1) }
                .map { "\(line.prefix(5)) \($0)" }
        }
        #expect(lines == ["Warni 1", "Error 2", "Error 3", "Error 4"])

        // Without patterns, a line that looks like one is of no interest
        let without = try await PatternSettingsTests.run([command, "--no-patterns"], right: text)
        #expect(without.status == 0)
        #expect(without.right == ["a.jpg"])
    }

    @Test("In the source, the same lines are only a warning, and a strange file gives a few")
    func source() async throws {
        let one = try await PatternSettingsTests.run(["cp"], left: "imagepath = {year}/{file}\n")
        #expect(one.status == 0)
        #expect(one.right == ["a.jpg"])
        #expect(
            one.stderr.contains("line 1: unknown setting `imagepath`. Did you mean `imagePath`?"))

        let many = try await PatternSettingsTests.run(
            ["cp"], left: String(repeating: "\u{1B}[2J {\n", count: 100))
        #expect(many.status == 0)
        #expect(many.stderr.split(separator: "\n").count { $0.hasPrefix("Warning") } == 6)
        #expect(many.stderr.contains("Warning: 95 more problems. 'files check' lists all of them"))
        #expect(!many.stderr.contains("\u{1B}"))
    }

    @Test("Settings that can't be read stop a command, because they can have been a pattern")
    func unreadable() async throws {
        let text = Data([0xFF, 0xFE, 0x64, 0x00])
        for (left, right, status) in [(nil, text, 2), (text, nil, 0)] as [(Data?, Data?, Int32)] {
            try await Sides.with(
                left: ["a.txt": Data("a".utf8)].merging(left.map { [".files": $0] } ?? [:]) { $1 },
                right: right.map { [".files": $0] } ?? [:]
            ) { sides in
                let run = { (flags: [String]) in
                    try TestHelpers.runFiles(
                        ["cp", sides.leftPath, sides.rightPath] + flags, in: sides.left)
                }
                let result = try run(["--no-patterns"])
                #expect(result.status == status)
                #expect(
                    result.stderr.contains("the file cannot be read: it is not UTF-8 text"))
                #expect(try run(["--no-config"]).status == 0)
            }
        }
    }

}

@Suite("Misspelled settings", .hegel)
struct MisspelledSettingProperties {
    private static let keys = ConfigKey.allCases.map(\.rawValue)

    /// One change to a key leads back to it
    @Test(.hegel(testCases: 2_000))
    func oneChangeIsFound() throws {
        try property(reaching: ["left out", "added", "changed", "swapped", "other case"]) { tc in
            let key = try tc.draw(.element(of: Self.keys), named: "key")
            var characters = Array(key)
            let index = try tc.draw(.int(in: 0...characters.count - 1), named: "index")
            let other = try tc.draw(
                .character(
                    of: .characters("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-0")),
                named: "other")
            let change = try tc.draw(
                .element(of: ["left out", "added", "changed", "swapped", "other case"]),
                named: "change")
            switch change {
                case "left out": characters.remove(at: index)
                case "added": characters.insert(other, at: index)
                case "changed": characters[index] = other
                case "swapped": characters.swapAt(index, index == 0 ? 1 : index - 1)
                default: characters = Array(key.uppercased())
            }
            #expect(String(characters).misspelled(oneOf: Self.keys) == key)
            try tc.event(change)
        }
    }

    /// A word gets a suggestion if it is two changes or fewer from a name, or one change in a
    /// word of fewer than six characters, and no suggestion if it is further from all names.
    /// No name has a digit, so each digit in the word is one change from every name.
    @Test(.hegel(testCases: 2_000), arguments: MediaKind.allCases.map(tags))
    func onlyAFewChangesAreFound(tags: [String]) throws {
        let names = tags + Self.keys
        try property(reaching: ["found", "too far", "too far for a short word"]) { tc in
            var characters = Array(try tc.draw(.element(of: names), named: "name"))
            for _ in 0..<(try tc.draw(.int(in: 0...5), named: "changes")) {
                let digit = try tc.draw(.character(of: .characters("0123456789")), named: "digit")
                let index = try tc.draw(.int(in: 0...characters.count - 1), named: "index")
                if try tc.draw(.bool(), named: "is added") {
                    characters.insert(digit, at: index)
                } else {
                    characters[index] = digit
                }
            }
            let changes = characters.count(where: \.isNumber)
            let isNear = changes <= (characters.count < 6 ? 1 : 2)
            #expect((String(characters).misspelled(oneOf: names) != nil) == isNear)
            try tc.event(isNear ? "found" : "too far")
            if changes == 2, !isNear { try tc.event("too far for a short word") }
        }
    }

    private static func tags(of kind: MediaKind) -> [String] {
        PathTag.tags(of: kind).map(\.rawValue)
    }
}
