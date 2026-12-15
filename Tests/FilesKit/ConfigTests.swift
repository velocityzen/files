import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("Config")
struct ConfigTests {
    @Test("Empty config has all nil values")
    func emptyConfig() {
        let config = Config()
        #expect(config.matchPrecision == nil)
        #expect(config.sizeTolerance == nil)
        #expect(config.recursive == nil)
        #expect(config.deletions == nil)
        #expect(config.showMoreRight == nil)
        #expect(config.dryRun == nil)
        #expect(config.verbose == nil)
        #expect(config.format == nil)
        #expect(config.twoWay == nil)
        #expect(config.conflictResolution == nil)
        #expect(config.noIgnore == nil)
    }

    @Test("Load config from left directory")
    func loadFromLeftDirectory() async throws {
        let leftFiles = [
            ".files": "matchPrecision = 0.8\nsizeTolerance = 0.2\n",
            "file.txt": "content",
        ]
        let rightFiles = ["file.txt": "content"]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.matchPrecision == 0.8)
        #expect(config.sizeTolerance == 0.2)
    }

    @Test("Load config from right directory")
    func loadFromRightDirectory() async throws {
        let leftFiles = ["file.txt": "content"]
        let rightFiles = [
            ".files": "recursive = false\ndeletions = true\n",
            "file.txt": "content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.recursive == false)
        #expect(config.deletions == true)
    }

    @Test("Right directory config overrides left")
    func rightOverridesLeft() async throws {
        let leftFiles = [
            ".files": "matchPrecision = 0.8\nsizeTolerance = 0.1\n"
        ]
        let rightFiles = [
            ".files": "matchPrecision = 0.9\n"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.matchPrecision == 0.9)
        #expect(config.sizeTolerance == 0.1)
    }

    @Test("All config options are parsed")
    func allOptionsAreParsed() async throws {
        let configContent = """
            matchPrecision = 0.7
            sizeTolerance = 0.3
            concurrentReads = 16
            recursive = false
            deletions = true
            showMoreRight = true
            dryRun = true
            verbose = true
            format = json
            twoWay = true
            conflictResolution = left
            noIgnore = true
            """

        let leftFiles = [".files": configContent]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.matchPrecision == 0.7)
        #expect(config.sizeTolerance == 0.3)
        #expect(config.concurrentReads == 16)
        #expect(config.recursive == false)
        #expect(config.deletions == true)
        #expect(config.showMoreRight == true)
        #expect(config.dryRun == true)
        #expect(config.verbose == true)
        #expect(config.format == "json")
        #expect(config.twoWay == true)
        #expect(config.conflictResolution == "left")
        #expect(config.noIgnore == true)
    }

    @Test("Comments and empty lines are ignored")
    func commentsAndEmptyLines() async throws {
        let configContent = """
            # This is a comment
            matchPrecision = 0.8

            # Another comment
            sizeTolerance = 0.2
            """

        let leftFiles = [".files": configContent]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.matchPrecision == 0.8)
        #expect(config.sizeTolerance == 0.2)
    }

    @Test("Invalid values are ignored")
    func invalidValuesIgnored() async throws {
        let configContent = """
            matchPrecision = notanumber
            recursive = maybe
            unknownKey = value
            sizeTolerance = 0.5
            concurrentReads = 0
            """

        let leftFiles = [".files": configContent]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.matchPrecision == nil)
        #expect(config.recursive == nil)
        #expect(config.sizeTolerance == 0.5)
        // Reading nothing at once would skip every comparison
        #expect(config.concurrentReads == nil)
    }

    @Test("No .files files returns empty config")
    func noConfigFiles() async throws {
        let leftFiles = ["file.txt": "content"]
        let rightFiles = ["file.txt": "content"]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.matchPrecision == nil)
        #expect(config.sizeTolerance == nil)
        #expect(config.recursive == nil)
    }

    @Test("Merge preserves non-nil values from base")
    func mergePreservesBase() {
        var base = Config()
        base.matchPrecision = 0.8
        base.recursive = true

        let overlay = Config()

        let merged = base.merged(with: overlay)
        #expect(merged.matchPrecision == 0.8)
        #expect(merged.recursive == true)
    }

    @Test("Merge overrides with non-nil values")
    func mergeOverrides() {
        var base = Config()
        base.matchPrecision = 0.8
        base.recursive = true

        var overlay = Config()
        overlay.matchPrecision = 0.9

        let merged = base.merged(with: overlay)
        #expect(merged.matchPrecision == 0.9)
        #expect(merged.recursive == true)
    }

    @Test("Bool values accept various formats")
    func boolFormats() async throws {
        let configContent = """
            recursive = yes
            deletions = no
            showMoreRight = 1
            dryRun = 0
            verbose = true
            noIgnore = false
            """

        let leftFiles = [".files": configContent]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let config = await Config.load(
            leftPath: leftDir.path(percentEncoded: false),
            rightPath: rightDir.path(percentEncoded: false)
        )

        #expect(config.recursive == true)
        #expect(config.deletions == false)
        #expect(config.showMoreRight == true)
        #expect(config.dryRun == false)
        #expect(config.verbose == true)
        #expect(config.noIgnore == false)
    }

    @Test(".files is not copied during sync")
    func filesConfigNotCopied() async throws {
        let leftFiles = [
            ".files": "matchPrecision = 0.8\n",
            "data.txt": "important data",
            "config.json": "{}",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let ignore = Ignore(patterns: [])

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            ignore: ignore
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 2)
        #expect(results.operations.count == 2)

        let filesConfigPath = rightDir.appendingPathComponent(".files")
        #expect(!TestHelpers.fileExists(at: filesConfigPath))

        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("data.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("config.json")))
    }

    @Test("Config values applied in directory comparison")
    func configAppliedInComparison() async throws {
        let leftFiles = [
            ".files": "matchPrecision = 0.8\nsizeTolerance = 0.3\n",
            "report.txt": String(repeating: "a", count: 100),
        ]
        let rightFiles = [
            "reprot.txt": String(repeating: "b", count: 120)
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        // Without config (exact matching) — files are unrelated
        let diffExact = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diffExact.onlyInLeft.contains("report.txt"))
        #expect(diffExact.onlyInRight.contains("reprot.txt"))

        // With config values — fuzzy match + size tolerance → common
        let diffFuzzy = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8,
            sizeTolerance: 0.3
        ).unwrap()

        #expect(diffFuzzy.common.contains("report.txt"))
        #expect(diffFuzzy.onlyInLeft.isEmpty)
    }
}

// MARK: - Properties

/// `Config.load` against a model of each `.files`, and `merged` against its documented rule.
@Suite("Config properties", .hegel)
struct ConfigProperties {
    enum Kind: Sendable { case fraction, count, flag, text }

    /// Every setting, in the order `removeDestructiveSettings` reports them
    static let keys: [(name: String, kind: Kind, destructive: Bool)] = [
        ("matchPrecision", .fraction, true), ("sizeTolerance", .fraction, false),
        ("concurrentReads", .count, false), ("recursive", .flag, false),
        ("deletions", .flag, true), ("showMoreRight", .flag, false), ("dryRun", .flag, false),
        ("verbose", .flag, false), ("format", .text, false), ("twoWay", .flag, true),
        ("conflictResolution", .text, true), ("noIgnore", .flag, true),
    ]

    /// Each setting's value as text, unset ones left out
    static func fields(_ config: Config) -> [String: String] {
        let values: [String: String?] = [
            "matchPrecision": config.matchPrecision.map { "\($0)" },
            "sizeTolerance": config.sizeTolerance.map { "\($0)" },
            "concurrentReads": config.concurrentReads.map { "\($0)" },
            "recursive": config.recursive.map { "\($0)" },
            "deletions": config.deletions.map { "\($0)" },
            "showMoreRight": config.showMoreRight.map { "\($0)" },
            "dryRun": config.dryRun.map { "\($0)" },
            "verbose": config.verbose.map { "\($0)" },
            "format": config.format,
            "twoWay": config.twoWay.map { "\($0)" },
            "conflictResolution": config.conflictResolution,
            "noIgnore": config.noIgnore.map { "\($0)" },
        ]
        return values.compactMapValues { $0 }
    }

    /// The text written after `=`, and the value it should set, as `fields` prints it
    static func value(_ kind: Kind) -> Gen<(written: String, expected: String?)> {
        switch kind {
            case .fraction:
                // From 0.0 to 1.0, as the README's table gives
                return .oneOf(
                    Gen.double(in: -2...2).map { ("\($0)", (0...1).contains($0) ? "\($0)" : nil) },
                    .element(of: [
                        ("1", "1.0"), (".5", "0.5"), ("+1", "1.0"), ("0", "0.0"), ("1e-1", "0.1"),
                        ("1e2", nil), ("inf", nil), ("nan", nil), ("-0.5", nil), ("1.0000001", nil),
                        ("high", nil), ("0,5", nil), ("1.2.3", nil),
                    ]))
            case .count:
                return .oneOf(
                    Gen.int(in: 1...64).map { ("\($0)", "\($0)") },
                    .element(of: [
                        ("+3", "3"), ("0", nil), ("-2", nil), ("2.5", nil), ("x", nil),
                        ("99999999999999999999", nil),
                    ]))
            case .flag:
                return .element(of: [
                    ("true", "true"), ("TRUE", "true"), ("Yes", "true"), ("1", "true"),
                    ("false", "false"), ("No", "false"), ("0", "false"), ("fAlSe", "false"),
                    ("maybe", nil), ("on", nil), ("2", nil),
                ])
            case .text:
                // A `#` starts a comment, so the value ends before it
                return Gen.string(of: .characters("aZ é=#-_\t"), count: 1...8).map { written in
                    let trimmed = written.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
                    return (written, trimmed.isEmpty ? nil : trimmed)
                }
        }
    }

    /// A `.files`: absent, not UTF-8, or lines that set some settings once each, among
    /// comments, blank lines and lines that set nothing
    enum File: Sendable, CustomStringConvertible {
        case absent
        case unreadable
        case text(content: String, settings: [String: String?])

        var description: String {
            switch self {
                case .absent: "absent"
                case .unreadable: "unreadable"
                case .text(let content, _): content.debugDescription
            }
        }
    }

    static let file: Gen<File> = Gen { tc in
        switch try tc.draw(.int(in: 0...5)) {
            case 0: return .absent
            case 1: return .unreadable
            default: break
        }
        var lines: [(order: Int, line: String)] = []
        var settings: [String: String?] = [:]
        for key in Self.keys where try tc.draw(.bool(probability: 0.4)) {
            let (written, expected) = try tc.draw(Self.value(key.kind))
            let indentation = try tc.draw(.element(of: ["", "  ", "\t"]))
            let separator = try tc.draw(.element(of: ["=", " = ", "  =", "= ", "\t=\t"]))
            let comment = try tc.draw(.element(of: ["", "", " # note", "#", "\t# a = b", " ## x # y"]))
            lines.append((try tc.draw(.int(in: 0...100)), indentation + key.name + separator + written + comment))
            settings[key.name] = expected
        }
        let noise = try tc.draw(
            .array(
                of: .element(of: [
                    "", "   ", "# deletions = true", "  # twoWay = true", "unknownKey = 1",
                    "Deletions = true", "deletions", "= true", "deletions =", "#noIgnore=1",
                ]),
                count: 0...4))
        for line in noise {
            lines.append((try tc.draw(.int(in: 0...100)), line))
        }
        let lineEnding = try tc.draw(.element(of: ["\n", "\r\n", "\r"]))
        let byteOrderMark = try tc.draw(.bool(probability: 0.2))
        let content =
            (byteOrderMark ? "\u{FEFF}" : "")
            + lines.sorted { $0.order < $1.order }.map(\.line).joined(separator: lineEnding)
            + (try tc.draw(.bool()) ? lineEnding : "")
        return .text(content: content, settings: settings)
    }

    static func write(_ file: File, in directory: URL) throws {
        let url = directory.appendingPathComponent(".files")
        switch file {
            case .absent: break
            case .unreadable: try Data([0x80, 0x81, 0xFE]).write(to: url)
            case .text(let content, _): try Data(content.utf8).write(to: url)
        }
    }

    /// Each setting comes from the right `.files` when it sets it, else from the left one.
    /// A comment runs from `#` to the end of its line, also after a value. A value that
    /// doesn't parse as its type, an unknown key and a line without a value set nothing. Without `trustLeft`, the left's settings that can delete or
    /// overwrite files are dropped and reported, in order, as `key = value`. Only the files
    /// that exist and are text are listed as loaded.
    @Test(.hegel(testCases: 500))
    func loadingFollowsEachFileAndPrecedence() async throws {
        try await property(
            examples: [
                // A comment after a value once made the value invalid, so this set nothing
                [
                    "left": File.absent,
                    "right": File.text(content: "dryRun = true # preview first\n", settings: ["dryRun": "true"]),
                    "trustLeft": true,
                ],
                // A source's matchPrecision once paired unrelated files in a sync
                [
                    "left": File.text(content: "matchPrecision = 0\n", settings: ["matchPrecision": "0.0"]),
                    "right": File.absent,
                    "trustLeft": false,
                ],
            ],
            reaching: ["dropped a setting", "right overrode left", "byte order mark", "a comment after a value"]
        ) { tc in
            let left = try tc.draw(Self.file, named: "left")
            let right = try tc.draw(Self.file, named: "right")
            let trustLeft = try tc.draw(.bool(), named: "trustLeft")
            let leftDirectory = try TestHelpers.createTestDirectory(files: [:])
            let rightDirectory = try TestHelpers.createTestDirectory(files: [:])
            defer {
                try? TestHelpers.cleanupTestDirectory(leftDirectory)
                try? TestHelpers.cleanupTestDirectory(rightDirectory)
            }
            try Self.write(left, in: leftDirectory)
            try Self.write(right, in: rightDirectory)
            let leftPath = leftDirectory.path(percentEncoded: false)
            let rightPath = rightDirectory.path(percentEncoded: false)

            let config = await Config.load(leftPath: leftPath, rightPath: rightPath, trustLeft: trustLeft)

            var expected: [String: String] = [:]
            var ignored: [String] = []
            var loaded: [String] = []
            for (index, (file, directory)) in [(left, leftPath), (right, rightPath)].enumerated() {
                guard case .text(_, var settings) = file else {
                    continue
                }
                let path = URL(fileURLWithPath: directory).appendingPathComponent(".files").path(percentEncoded: false)
                loaded.append(path)
                if index == 0 && !trustLeft {
                    for key in Self.keys where key.destructive {
                        if let value = settings[key.name] ?? nil {
                            ignored.append("\(path): \(key.name) = \(value)")
                        }
                        settings[key.name] = nil
                    }
                }
                if index == 1, settings.contains(where: { $0.value != nil && expected[$0.key] != nil }) {
                    try tc.event("right overrode left")
                }
                expected.merge(settings.compactMapValues { $0 }) { $1 }
            }

            #expect(Self.fields(config) == expected)
            #expect(config.ignoredSettings.map { "\($0.file): \($0.setting)" } == ignored)
            #expect(config.loadedFiles == loaded)
            if !ignored.isEmpty { try tc.event("dropped a setting") }
            for file in [left, right] {
                if case .text(let content, let settings) = file,
                    content.split(whereSeparator: \.isNewline).contains(where: { line in
                        settings.keys.contains { line.drop { $0 == " " || $0 == "\t" }.hasPrefix($0) } && line.contains("#")
                    })
                {
                    try tc.event("a comment after a value")
                }
            }
            if case .text(let content, _) = left, content.hasPrefix("\u{FEFF}") { try tc.event("byte order mark") }
            if case .text(let content, _) = right, content.hasPrefix("\u{FEFF}") { try tc.event("byte order mark") }
        }
    }

    static let config: Gen<Config> = Gen { tc in
        var config = Config()
        config.matchPrecision = try tc.draw(.optional(.double(in: 0...1)))
        config.sizeTolerance = try tc.draw(.optional(.double(in: 0...1)))
        config.concurrentReads = try tc.draw(.optional(.int(in: 1...8)))
        config.recursive = try tc.draw(.optional(.bool()))
        config.deletions = try tc.draw(.optional(.bool()))
        config.showMoreRight = try tc.draw(.optional(.bool()))
        config.dryRun = try tc.draw(.optional(.bool()))
        config.verbose = try tc.draw(.optional(.bool()))
        config.format = try tc.draw(.optional(.element(of: ["text", "json", ""])))
        config.twoWay = try tc.draw(.optional(.bool()))
        config.conflictResolution = try tc.draw(.optional(.element(of: ["newest", "left", "skip"])))
        config.noIgnore = try tc.draw(.optional(.bool()))
        return config
    }
    .printed { config, printer in printer.text(Self.fields(config).sorted { $0.key < $1.key }.description) }

    /// Merging takes each of the other's set values and keeps the rest, so an empty config
    /// changes nothing on either side and merging is associative.
    @Test(.hegel(testCases: 500))
    func mergingTakesTheOthersSetValues() throws {
        try property { tc in
            let base = try tc.draw(Self.config, named: "base")
            let other = try tc.draw(Self.config, named: "other")
            let third = try tc.draw(Self.config, named: "third")

            #expect(Self.fields(base.merged(with: other)) == Self.fields(base).merging(Self.fields(other)) { $1 })
            #expect(Self.fields(Config().merged(with: base)) == Self.fields(base))
            #expect(Self.fields(base.merged(with: Config())) == Self.fields(base))
            #expect(
                Self.fields(base.merged(with: other).merged(with: third))
                    == Self.fields(base.merged(with: other.merged(with: third))))
        }
    }
}
