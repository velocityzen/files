import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("Fuzzy pair selection and sync")
struct FuzzyPairTests {
    // MARK: - Pair selection

    @Test("The most similar pair wins, whatever the iteration order")
    func bestPairWins() async {
        // file_abcd.txt is closer to file_abc.txt than file_ab.txt is
        for _ in 0..<20 {
            let matches = await findFuzzyMatches(
                leftFiles: ["file_ab.txt", "file_abcd.txt"],
                rightFiles: ["file_abc.txt"],
                threshold: 0.8
            )
            #expect(matches == ["file_abcd.txt": "file_abc.txt"])
        }
    }

    @Test("Ties prefer the same directory, then the first path")
    func tiesAreDeterministic() async {
        let sameDirectory = await findFuzzyMatches(
            leftFiles: ["a/report.txt"],
            rightFiles: ["b/report1.txt", "a/report1.txt"],
            threshold: 0.8
        )
        #expect(sameDirectory == ["a/report.txt": "a/report1.txt"])

        let pathOrder = await findFuzzyMatches(
            leftFiles: ["doc_b.txt", "doc_a.txt"],
            rightFiles: ["doc_c.txt"],
            threshold: 0.8
        )
        #expect(pathOrder == ["doc_a.txt": "doc_c.txt"])
    }

    // MARK: - Scan settings

    @Test("One-way fuzzy copy does not match ignored destination files")
    func fuzzyRespectsIgnore() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: ["report1.txt": "same"])
        let rightDir = try TestHelpers.createTestDirectory(files: ["report2.txt": "same"])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                mode: .oneWay,
                ignore: Ignore(patterns: ["report2.txt"]),
                matchPrecision: 0.8
            ))

        #expect(results.operations.map(\.relativePath) == ["report1.txt"])
        #expect(results.operations.first?.type == .copy)
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("report1.txt")))
    }

    @Test("Non-recursive fuzzy copy does not match files in subdirectories")
    func fuzzyRespectsRecursive() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: ["report1.txt": "same"])
        let rightDir = try TestHelpers.createTestDirectory(files: ["sub/report2.txt": "same"])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                mode: .oneWay,
                recursive: false,
                ignore: Ignore(patterns: []),
                matchPrecision: 0.8
            ))

        #expect(results.operations.map(\.relativePath) == ["report1.txt"])
        #expect(results.operations.first?.type == .copy)
    }

    // MARK: - Recorded pairs

    @Test("The difference records which right file each left file matched")
    func differenceRecordsMatches() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [
            "report.txt": "new",
            "same.txt": "same",
        ])
        let rightDir = try TestHelpers.createTestDirectory(files: [
            "reprot.txt": "old",
            "same.txt": "same",
        ])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            ignore: Ignore(patterns: []),
            matchPrecision: 0.8
        ).get()

        #expect(diff.modified == ["report.txt"])
        #expect(diff.matches == ["report.txt": "reprot.txt"])
        #expect(diff.rightPath(for: "report.txt") == "reprot.txt")
        #expect(diff.rightPath(for: "same.txt") == "same.txt")
    }

    @Test("Snapshots keep matches, and older snapshots without them still load")
    func snapshotMatchesCoding() throws {
        let diff = DirectoryDifference(
            onlyInLeft: [], onlyInRight: [], common: [], modified: ["report.txt"],
            matches: ["report.txt": "reprot.txt"]
        )
        let decoded = try JSONDecoder().decode(
            DirectoryDifference.self, from: try JSONEncoder().encode(diff))
        #expect(decoded.matches == diff.matches)

        let older = Data(
            #"{"onlyInLeft":[],"onlyInRight":["a.txt"],"common":[],"modified":[]}"#.utf8)
        let decodedOlder = try JSONDecoder().decode(DirectoryDifference.self, from: older)
        #expect(decodedOlder.onlyInRight == ["a.txt"])
        #expect(decodedOlder.matches.isEmpty)
    }

    // MARK: - Two-way sync

    @Test("Two-way newest resolves a fuzzy pair between the two actual files")
    func twoWayNewestUsesMatchedPair() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [:])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        try TestHelpers.createFile(
            at: leftDir.appendingPathComponent("notes1.txt"), content: "older left",
            modificationDate: Date(timeIntervalSince1970: 1_000_000))
        try TestHelpers.createFile(
            at: rightDir.appendingPathComponent("notes2.txt"), content: "newer right",
            modificationDate: Date(timeIntervalSince1970: 2_000_000))

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                mode: .twoWay(conflictResolution: .keepNewest),
                ignore: Ignore(patterns: []),
                matchPrecision: 0.8
            ))

        #expect(results.failed == 0)
        #expect(results.operations.map(\.type) == [.update])
        #expect(
            try TestHelpers.readFile(at: leftDir.appendingPathComponent("notes1.txt"))
                == "newer right")
        // Each side keeps its own name
        #expect(!TestHelpers.fileExists(at: leftDir.appendingPathComponent("notes2.txt")))
        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("notes1.txt")))
    }

    @Test("Two-way keep-left overwrites the matched right file in place")
    func twoWayKeepLeftUsesMatchedPair() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: ["notes1.txt": "left wins"])
        let rightDir = try TestHelpers.createTestDirectory(files: ["notes2.txt": "right loses"])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                mode: .twoWay(conflictResolution: .keepLeft),
                ignore: Ignore(patterns: []),
                matchPrecision: 0.8
            ))

        #expect(results.failed == 0)
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("notes2.txt"))
                == "left wins")
        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("notes1.txt")))
    }
}

// MARK: - Properties

/// `findFuzzyMatches` against its contract: a one-to-one pairing of left and right files whose
/// names are at least `threshold` alike, chosen best pair first. Names come from a small
/// alphabet and a few folders, so close names, equal names in different folders and ties are
/// common. A name can start with a mark that joins the folder's slash into one `Character`,
/// and the slash still ends the folder: paths split on the "/" scalar, as the file system does.
@Suite("Fuzzy pairing properties", .hegel)
struct FuzzyPairProperties {
    static let path: Gen<String> = Hegel.zip(
        Gen.element(of: ["", "a/", "b/", "a/b/"]),
        Gen.oneOf(
            Gen.string(of: .characters("ab-"), count: 0...6),
            Gen.string(of: .characters("ab\u{301}\u{200D}"), count: 0...6),
            Gen.string(count: 0...10),
            // Around the 64 characters the bit-parallel distance takes
            Gen.string(of: .characters("ab-"), count: 58...68)
        ),
        Gen.element(of: ["", ".txt", ".mp3"])
    )
    .map { directory, stem, pathExtension in
        directory
            + String(String.UnicodeScalarView(stem.unicodeScalars.map { $0 == "/" ? "_" : $0 }))
            + pathExtension
    }
    .filter { !$0.isEmpty && $0.unicodeScalars.last != "/" }

    static let paths: Gen<Set<String>> = .set(of: path, count: 0...8)

    /// How many characters a path's name has, after its last "/" scalar, as pairing counts
    static func nameLength(_ path: String) -> Int {
        let scalars = path.unicodeScalars
        let start = scalars.lastIndex(of: "/").map(scalars.index(after:)) ?? scalars.startIndex
        return String(scalars[start...]).count
    }

    static let threshold: Gen<Double> = .oneOf(
        .element(of: [0.0, 0.5, 0.8, 1.0, 1.5, -1.0, .nan]),
        .double(in: 0...1)
    )

    /// Each left file is paired with at most one right file and the other way round, only
    /// with files it was given, and only when their names are at least `threshold` alike.
    @Test(.hegel(testCases: 1_000))
    func pairsAreOneToOneAndAboveTheThreshold() async throws {
        // The accent joined the slash into one character, so the right file's name was its
        // whole path, "b" and an accented slash, which is half like "b"
        try await property(
            examples: [["left": Set(["b"]), "right": Set(["b/\u{301}"]), "threshold": 0.5]],
            reaching: ["paired files"]
        ) { tc in
            let left = try tc.draw(Self.paths, named: "left")
            let right = try tc.draw(Self.paths, named: "right")
            let threshold = try tc.draw(Self.threshold, named: "threshold")

            let matches = await findFuzzyMatches(
                leftFiles: left, rightFiles: right, threshold: threshold)

            #expect(Set(matches.keys).isSubset(of: left))
            #expect(Set(matches.values).isSubset(of: right))
            #expect(Set(matches.values).count == matches.count)
            for (leftFile, rightFile) in matches {
                #expect(Self.similarity(leftFile, rightFile) >= threshold)
            }
            if !matches.isEmpty {
                try tc.event("paired files")
            }
        }
    }

    /// Pairs are assigned best first, so no pair that was passed over ranks above what both
    /// of its files got: neither file was paired, or each was paired with a better-ranked
    /// match. Ranked by similarity, then same folder, then path. With nobody paired at all
    /// this says every pair above the threshold was taken.
    @Test(.hegel(testCases: 1_000))
    func noPassedOverPairIsBetterForBothFiles() async throws {
        try await property(
            examples: [
                // The accent joined each folder's slash into one character, so both whole paths
                // were compared as names and the equal names went unpaired
                ["left": Set(["a/\u{301}x"]), "right": Set(["b/\u{301}x"]), "threshold": 1.0]
            ],
            reaching: [
                "a left file lost its best pair", "a file stayed unpaired",
                "a slash joined to a mark",
            ]
        ) { tc in
            let left = try tc.draw(Self.paths, named: "left")
            let right = try tc.draw(Self.paths, named: "right")
            let threshold = try tc.draw(Self.threshold, named: "threshold")

            let matches = await findFuzzyMatches(
                leftFiles: left, rightFiles: right, threshold: threshold)
            let partner = Dictionary(uniqueKeysWithValues: matches.map { ($1, $0) })

            for leftFile in left {
                for rightFile in right where matches[leftFile] != rightFile {
                    let rank = Self.rank(leftFile, rightFile)
                    guard rank.similarity >= threshold else {
                        continue
                    }
                    let leftPrefers =
                        matches[leftFile].map { rank < Self.rank(leftFile, $0) } ?? true
                    let rightPrefers =
                        partner[rightFile].map { rank < Self.rank($0, rightFile) } ?? true
                    #expect(
                        !(leftPrefers && rightPrefers),
                        "\(leftFile) and \(rightFile) rank above the pairs they got")
                    if leftPrefers {
                        try tc.event("a left file lost its best pair")
                    }
                }
            }
            if matches.count < min(left.count, right.count) {
                try tc.event("a file stayed unpaired")
            }
            // A slash that a mark after it joins into one `Character`
            if left.union(right).contains(where: {
                $0.lastIndex(of: "/") != $0.unicodeScalars.lastIndex(of: "/")
            }) {
                try tc.event("a slash joined to a mark")
            }
        }
    }

    /// The pairing is the one the plain algorithm gives, which computes every pair's whole
    /// distance in one loop: the edit limits, the rows left out, the numbered characters and
    /// the lengths skipped change no pair, and neither does how the left names are split
    /// across tasks.
    @Test(.hegel(testCases: 1_000))
    func pairingMatchesThePlainAlgorithm() async throws {
        try await property(
            reaching: ["paired files", "split across tasks", "a name past 64 characters"]
        ) { tc in
            let left = try tc.draw(Self.paths, named: "left")
            let right = try tc.draw(Self.paths, named: "right")
            let threshold = try tc.draw(Self.threshold, named: "threshold")
            let pairsPerTask = try tc.draw(.int(in: 1...80), named: "pairsPerTask")

            let matches = await findFuzzyMatches(
                leftFiles: left, rightFiles: right, threshold: threshold,
                pairsPerTask: pairsPerTask)

            #expect(matches == Self.plainMatches(left, right, threshold: threshold))
            if !matches.isEmpty {
                try tc.event("paired files")
            }
            if !right.isEmpty, max(1, pairsPerTask / right.count) < left.count {
                try tc.event("split across tasks")
            }
            if left.union(right).contains(where: { Self.nameLength($0) > longestBitParallelPattern }
            ) {
                try tc.event("a name past 64 characters")
            }
        }
    }

    /// Fuzzy pairing done the plain way: every pair alike enough, ranked, and taken best
    /// first while both of its files are free
    static func plainMatches(_ left: Set<String>, _ right: Set<String>, threshold: Double)
        -> [String: String]
    {
        let ranked = left.flatMap { leftFile in right.map { rank(leftFile, $0) } }
            .filter { $0.similarity >= threshold }
            .sorted()
        var matches: [String: String] = [:]
        var paired = Set<String>()
        for rank in ranked where matches[rank.left] == nil && !paired.contains(rank.right) {
            matches[rank.left] = rank.right
            paired.insert(rank.right)
        }
        return matches
    }

    /// How good a pair is. A smaller rank comes first.
    struct Rank: Comparable {
        let similarity: Double
        let sameDirectory: Bool
        let left: String
        let right: String

        static func < (a: Rank, b: Rank) -> Bool {
            if a.similarity != b.similarity { return a.similarity > b.similarity }
            if a.sameDirectory != b.sameDirectory { return a.sameDirectory }
            if a.left != b.left { return a.left < b.left }
            return a.right < b.right
        }
    }

    static func rank(_ left: String, _ right: String) -> Rank {
        Rank(
            similarity: similarity(left, right),
            sameDirectory: directory(left) == directory(right),
            left: left, right: right)
    }

    /// Fuzzy matching compares file names only
    static func similarity(_ left: String, _ right: String) -> Double {
        stringSimilarity(name(left), name(right))
    }

    static func name(_ path: String) -> String {
        guard let slash = path.unicodeScalars.lastIndex(of: "/") else {
            return path
        }
        return String(path.unicodeScalars[path.unicodeScalars.index(after: slash)...])
    }

    static func directory(_ path: String) -> String {
        guard let slash = path.unicodeScalars.lastIndex(of: "/") else {
            return ""
        }
        return String(path.unicodeScalars[..<slash])
    }
}
