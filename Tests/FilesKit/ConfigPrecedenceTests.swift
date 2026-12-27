import Foundation
import HegelTesting
import Testing

@testable import FilesKit
@testable import files

@Suite("Config precedence and trust")
struct ConfigPrecedenceTests {
    // MARK: - Names a .files takes

    @Test(".files takes exactly the format and strategy names the options take")
    func settingsNamesMatchTheOptions() {
        #expect(Set(Config.formats) == Set(OutputFormat.allCases.map(\.rawValue)))
        let strategies =
            Files.ConflictResolutionOption.allCases.map(\.rawValue) + ["left", "right"]
        #expect(Set(Config.conflictResolutions) == Set(strategies))
        #expect(strategies.allSatisfy { Files.ConflictResolutionOption(argument: $0) != nil })
    }

    // MARK: - Untrusted left .files

    @Test("Untrusted left .files drops settings that delete or overwrite files")
    func untrustedLeftDropsDestructiveSettings() async throws {
        let leftFiles = [
            ".files":
                "deletions = true\ntwoWay = true\nconflictResolution = left\nnoIgnore = true\nmatchPrecision = 0.8\nsizeTolerance = 0.5\n"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false),
            trustLeft: false
        )

        #expect(config.deletions == nil)
        #expect(config.twoWay == nil)
        #expect(config.conflictResolution == nil)
        #expect(config.noIgnore == nil)
        #expect(config.matchPrecision == nil)
        #expect(config.sizeTolerance == nil)
        #expect(
            config.ignoredSettings.map(\.setting) == [
                "matchPrecision = 0.8", "sizeTolerance = 0.5", "deletions = true",
                "twoWay = true",
                "conflictResolution = left",
                "noIgnore = true",
            ])
        #expect(config.ignoredSettings.allSatisfy { $0.file.hasSuffix("/.files") })
    }

    @Test("The README and the example name each setting that only the destination can set")
    func documentedSettings() async throws {
        let values: [ConfigKey: String] = [
            .matchPrecision: "0.8", .sizeTolerance: "0.5", .concurrentReads: "2",
            .format: "json", .conflictResolution: "skip", .imagePath: "{file}",
            .musicPath: "{file}", .videoPath: "{file}",
        ]
        let settings = ConfigKey.allCases.map { "\($0.rawValue) = \(values[$0] ?? "true")" }
        let left = try TestHelpers.createTestDirectory(files: [
            ".files": settings.joined(separator: "\n")
        ])
        defer { try? TestHelpers.cleanupTestDirectory(left) }
        let config = await Config.load(
            leftPath: left.path(percentEncoded: false), rightPath: "/missing", trustLeft: false)
        let expected = Set(
            config.ignoredSettings.compactMap {
                $0.setting.split(separator: " ").first.map(String.init)
            })
        #expect(expected.count == 9)

        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let names = Set(ConfigKey.allCases.map(\.rawValue))
        let named = { (text: Substring) in
            Set(text.split { !$0.isLetter }.map(String.init)).intersection(names)
        }
        let readme = try String(contentsOf: root.appending(path: "README.md"), encoding: .utf8)
        let part = try #require(
            readme.firstMatch(of: /Some settings can delete[\s\S]*?only from the second folder/))
        #expect(named(part.output) == expected)
        let example = try String(
            contentsOf: root.appending(path: ".files.example"), encoding: .utf8)
        let comment = try #require(example.firstMatch(of: /For sync and cp,[\s\S]*?videoPath\./))
        #expect(named(comment.output) == expected)
    }

    @Test("A two-way sync says that deletions have no effect", arguments: [true, false])
    func deletionsInTwoWaySync(isTwoWay: Bool) throws {
        let directory = try TestHelpers.createTestDirectory(files: [
            "left/a.txt": "a", "right/a.txt": "a", "right/.files": "deletions = true\n",
        ])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let result = try TestHelpers.runFiles(
            ["sync", "left", "right"] + (isTwoWay ? ["--two-way"] : []), in: directory)
        #expect(result.status == 0)
        #expect(result.stderr.contains("'deletions' has no effect") == isTwoWay)
    }

    @Test("Untrusted left .files does not affect right .files")
    func untrustedLeftKeepsRightSettings() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [".files": "deletions = false\n"])
        let rightDir = try TestHelpers.createTestDirectory(files: [
            ".files": "deletions = true\ntwoWay = true\n"
        ])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false),
            trustLeft: false
        )

        #expect(config.deletions == true)
        #expect(config.twoWay == true)
        #expect(config.ignoredSettings.map(\.setting) == ["deletions = false"])
        #expect(config.loadedFiles.count == 2)
    }

    @Test("Left .files is trusted by default")
    func leftTrustedByDefault() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [".files": "deletions = true\n"])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.deletions == true)
        #expect(config.ignoredSettings.isEmpty)
    }

    // MARK: - CLI

    @Test("sync: source .files cannot enable deletions")
    func syncSourceConfigCannotDelete() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [
            ".files": "deletions = true\n",
            "a.txt": "a",
        ])
        let rightDir = try TestHelpers.createTestDirectory(files: ["precious.txt": "keep me"])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        var command = try Files.SyncCommand.parse([
            leftDir.path(percentEncoded: false), rightDir.path(percentEncoded: false),
        ])
        try await command.run()

        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("a.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("precious.txt")))
    }

    @Test("sync: source .files cannot enable two-way sync")
    func syncSourceConfigCannotEnableTwoWay() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [".files": "twoWay = true\n"])
        let rightDir = try TestHelpers.createTestDirectory(files: ["b.txt": "b"])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        var command = try Files.SyncCommand.parse([
            leftDir.path(percentEncoded: false), rightDir.path(percentEncoded: false),
        ])
        try await command.run()

        #expect(!TestHelpers.fileExists(at: leftDir.appendingPathComponent("b.txt")))
    }

    @Test("sync: --dry-run overrides dryRun = false in .files")
    func syncDryRunFlagOverridesConfig() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [
            ".files": "dryRun = false\n",
            "new.txt": "new",
        ])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        var command = try Files.SyncCommand.parse([
            leftDir.path(percentEncoded: false), rightDir.path(percentEncoded: false),
            "--dry-run",
        ])
        try await command.run()

        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("new.txt")))
    }

    @Test("sync: --no-deletions overrides deletions = true in destination .files")
    func syncNoDeletionsFlagOverridesConfig() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: ["a.txt": "a"])
        let rightDir = try TestHelpers.createTestDirectory(files: [
            ".files": "deletions = true\n",
            "extra.txt": "extra",
        ])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let left = leftDir.path(percentEncoded: false)
        let right = rightDir.path(percentEncoded: false)

        var keep = try Files.SyncCommand.parse([left, right, "--no-deletions"])
        try await keep.run()
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("extra.txt")))

        // Without the flag the destination .files applies
        var delete = try Files.SyncCommand.parse([left, right])
        try await delete.run()
        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("extra.txt")))
    }

    @Test("sync: --recursive overrides recursive = false in .files")
    func syncRecursiveFlagOverridesConfig() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [
            ".files": "recursive = false\n",
            "sub/nested.txt": "nested",
        ])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        var command = try Files.SyncCommand.parse([
            leftDir.path(percentEncoded: false), rightDir.path(percentEncoded: false),
            "--recursive",
        ])
        try await command.run()

        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("sub/nested.txt")))
    }

    @Test("cp: --dry-run overrides dryRun = false in .files")
    func copyDryRunFlagOverridesConfig() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [
            ".files": "dryRun = false\n",
            "new.txt": "new",
        ])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        var command = try Files.CopyCommand.parse([
            leftDir.path(percentEncoded: false), rightDir.path(percentEncoded: false),
            "--dry-run",
        ])
        try await command.run()

        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("new.txt")))
    }

    @Test("compare, sync and cp reject --concurrent-reads below 1 and accept 1")
    func concurrentReadsIsValidated() throws {
        let paths = ["left", "right"]
        for value in ["0", "-2"] {
            let arguments = paths + ["--concurrent-reads", value]
            #expect(throws: (any Error).self) { try Files.CompareCommand.parse(arguments) }
            #expect(throws: (any Error).self) { try Files.SyncCommand.parse(arguments) }
            #expect(throws: (any Error).self) { try Files.CopyCommand.parse(arguments) }
        }

        let one = paths + ["--concurrent-reads", "1"]
        #expect(try Files.CompareCommand.parse(one).concurrentReads == 1)
        #expect(try Files.SyncCommand.parse(one).concurrentReads == 1)
        #expect(try Files.CopyCommand.parse(one).concurrentReads == 1)
    }

    @Test("cp: source .files cannot disable ignore patterns")
    func copySourceConfigCannotDisableIgnore() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [
            ".files": "noIgnore = true\n",
            "local.db": "source copy",
        ])
        let rightDir = try TestHelpers.createTestDirectory(files: [
            ".filesignore": "local.db\n",
            "local.db": "destination copy",
        ])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        var command = try Files.CopyCommand.parse([
            leftDir.path(percentEncoded: false), rightDir.path(percentEncoded: false),
        ])
        try await command.run()

        let content = try TestHelpers.readFile(at: rightDir.appendingPathComponent("local.db"))
        #expect(content == "destination copy")
    }
}

// MARK: - Properties

/// The command line's options against what the README documents for them.
@Suite("Command line properties", .hegel)
struct CommandLineProperties {
    /// Each documented strategy, and `left` and `right` for source and destination
    static let strategies: [String: ConflictResolution] = [
        "newest": .keepNewest, "source": .keepLeft, "destination": .keepRight, "skip": .skip,
        "left": .keepLeft, "right": .keepRight,
    ]

    /// Every strategy name the README gives means that strategy, on the command line and in
    /// a `.files`, and nothing else is a strategy: not another case, a prefix, a longer word
    /// or a padded name.
    @Test(.hegel(testCases: 500))
    func conflictStrategiesParseByTheirNames() throws {
        // The README's `--conflict-resolution source` was once rejected
        try property(examples: [["name": "source"]], reaching: ["a strategy", "a near miss"]) {
            tc in
            let known = Gen.element(of: Array(Self.strategies.keys).sorted())
            let name = try tc.draw(
                .oneOf(
                    known,
                    // One change to a strategy's name
                    Hegel.zip(known, Gen.int(in: 0...5), Gen.int(in: 0...20)).map {
                        name, change, position in
                        var characters = Array(name)
                        let index = position % characters.count
                        switch change {
                            case 0: return name.uppercased()
                            case 1: return name.prefix(1).uppercased() + name.dropFirst()
                            case 2: return String(name.dropLast())
                            case 3: return name + "s"
                            case 4: return " " + name
                            default:
                                characters[index] = Character(characters[index].uppercased())
                                return String(characters)
                        }
                    },
                    .string(of: .characters("abcdefghijklmnopqrstuvwxyz-"), count: 0...12),
                    .string(count: 0...12)),
                named: "name")
            let expected = Self.strategies[name]
            let parsed = try? Files.SyncCommand.parse([
                "/a", "/b", "--two-way", "--conflict-resolution=\(name)",
            ])

            #expect(parsed?.conflictResolution?.resolution == expected)
            #expect((parsed != nil) == (expected != nil))
            #expect(
                Files.ConflictResolutionOption(argument: name)?.resolution == expected)
            if expected != nil {
                try tc.event("a strategy")
            } else if Self.strategies.keys.contains(where: {
                $0.lowercased() == name.lowercased().trimmingCharacters(in: .whitespaces)
                    || name.hasPrefix(String($0.dropLast()))
            }) {
                try tc.event("a near miss")
            }
        }
    }

    /// `--match-precision` and `--size-tolerance` take a value from 0.0 to 1.0, as the README
    /// gives, in every command that has them, and nothing else. An accepted value is the one
    /// written.
    @Test(.hegel(testCases: 500))
    func fractionsAreFromZeroToOne() throws {
        try property(reaching: ["accepted", "refused"]) { tc in
            let command = try tc.draw(.element(of: ["compare", "cp", "sync"]), named: "command")
            let option = try tc.draw(
                .element(of: ["--match-precision", "--size-tolerance"]), named: "option")
            let value = try tc.draw(
                .oneOf(
                    Gen.double(), Gen.double(in: -2...2),
                    .element(of: [
                        0, 1, -0.0, 1.0000001, 1.nextDown, 0.0.nextUp, .nan, .infinity, -.infinity,
                    ])),
                named: "value")
            let arguments = ["/a", "/b", "\(option)=\(value)"]
            let precision = option == "--match-precision"
            // The value the command holds, or nil when it refused the arguments
            let parsed: Double?? =
                switch command {
                    case "compare":
                        (try? Files.CompareCommand.parse(arguments)).map {
                            precision ? $0.matchPrecision : $0.sizeTolerance
                        }
                    case "cp":
                        (try? Files.CopyCommand.parse(arguments)).map {
                            precision ? $0.matchPrecision : $0.sizeTolerance
                        }
                    default:
                        (try? Files.SyncCommand.parse(arguments)).map {
                            precision ? $0.matchPrecision : $0.sizeTolerance
                        }
                }

            #expect((parsed != nil) == (0...1).contains(value), "\(command) \(option)=\(value)")
            if let parsed {
                #expect(parsed == value, "\(command) \(option)=\(value)")
            }
            try tc.event(parsed != nil ? "accepted" : "refused")
        }
    }

    /// `--concurrent-reads` takes 1 or more, as the README gives, in every command that has
    /// it, and nothing else. An accepted value is the one written.
    @Test(.hegel(testCases: 500))
    func concurrentReadsAreOneOrMore() throws {
        try property(reaching: ["accepted", "refused"]) { tc in
            let command = try tc.draw(.element(of: ["compare", "cp", "sync"]), named: "command")
            let value = try tc.draw(
                .oneOf(Gen.int(), Gen.int(in: -2...8), .element(of: [Int.min, Int.max, 0, 1])),
                named: "value")
            let arguments = ["/a", "/b", "--concurrent-reads=\(value)"]
            let parsed: Int?? =
                switch command {
                    case "compare":
                        (try? Files.CompareCommand.parse(arguments)).map(\.concurrentReads)
                    case "cp": (try? Files.CopyCommand.parse(arguments)).map(\.concurrentReads)
                    default: (try? Files.SyncCommand.parse(arguments)).map(\.concurrentReads)
                }

            #expect((parsed != nil) == (value >= 1), "\(command) --concurrent-reads=\(value)")
            if let parsed {
                #expect(parsed == value, "\(command) --concurrent-reads=\(value)")
            }
            try tc.event(parsed != nil ? "accepted" : "refused")
        }
    }

    /// `cp` and `sync` never copy the source's `.files` or `.filesignore` into the
    /// destination, in any case, and leave the destination's own as they were, also when
    /// `--no-ignore` or the destination's `noIgnore = true` turns `.filesignore` files off.
    /// The destination ends with its own files and the source's other file.
    @Test(.hegel(testCases: 100))
    func theToolsOwnFilesNeverReachTheDestination() async throws {
        try await property(
            examples: [
                // `--no-ignore` once let a mirror write the source's `.files` over the
                // destination's
                [
                    "command": "sync", "ignoreOff": "--no-ignore", "settingsName": ".files",
                    "ignoreName": ".filesignore", "destinationHasOwn": true,
                ],
                // On a case-insensitive volume the next run reads `.Files` as the destination's
                // settings, so the source's `deletions = true` took effect there
                [
                    "command": "cp", "ignoreOff": "", "settingsName": ".Files",
                    "ignoreName": ".filesignore", "destinationHasOwn": false,
                ],
            ],
            reaching: ["ignore files off", "spelled with a capital"]
        ) { tc in
            let command = try tc.draw(.element(of: ["cp", "sync"]), named: "command")
            let ignoreOff = try tc.draw(
                .element(of: ["", "--no-ignore", "noIgnore = true"]), named: "ignoreOff")
            let settingsName = try tc.draw(
                IgnoreProperties.inAnyCase(.just(".files")), named: "settingsName")
            let ignoreName = try tc.draw(
                IgnoreProperties.inAnyCase(.just(".filesignore")), named: "ignoreName")
            let destinationHasOwn = try tc.draw(.bool(), named: "destinationHasOwn")

            let leftDir = try TestHelpers.createTestDirectory(files: [
                settingsName: "deletions = true\nnoIgnore = true\n", ignoreName: "x\n",
                "a.txt": "a",
            ])
            var rightFiles: [String: String] = [:]
            let rightSettings =
                (ignoreOff == "noIgnore = true" ? "noIgnore = true\n" : "")
                + (destinationHasOwn ? "verbose = false\n" : "")
            if !rightSettings.isEmpty { rightFiles[".files"] = rightSettings }
            if destinationHasOwn { rightFiles[".filesignore"] = "y\n" }
            let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)
            defer {
                try? TestHelpers.cleanupTestDirectory(leftDir)
                try? TestHelpers.cleanupTestDirectory(rightDir)
            }
            let rightBefore = try Trees.read(rightDir)

            let arguments =
                [leftDir.path(percentEncoded: false), rightDir.path(percentEncoded: false)]
                + (ignoreOff == "--no-ignore" ? ["--no-ignore"] : [])
            await #expect(throws: Never.self) {
                if command == "cp" {
                    var copy = try Files.CopyCommand.parse(arguments)
                    try await copy.run()
                } else {
                    var sync = try Files.SyncCommand.parse(arguments)
                    try await sync.run()
                }
            }

            #expect(try Trees.read(rightDir) == rightBefore.merging(["a.txt": "a"]) { $1 })
            if !ignoreOff.isEmpty { try tc.event("ignore files off") }
            if settingsName != ".files" || ignoreName != ".filesignore" {
                try tc.event("spelled with a capital")
            }
        }
    }
}
