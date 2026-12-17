import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("String Distance Tests")
struct StringDistanceTests {

    // MARK: - Levenshtein Distance Tests

    @Test("Identical strings have zero distance")
    func testIdenticalStrings() {
        #expect(levenshteinDistance("hello", "hello") == 0)
        #expect(levenshteinDistance("", "") == 0)
        #expect(levenshteinDistance("test", "test") == 0)
    }

    @Test("Empty string distances")
    func testEmptyStrings() {
        #expect(levenshteinDistance("", "hello") == 5)
        #expect(levenshteinDistance("hello", "") == 5)
        #expect(levenshteinDistance("", "") == 0)
    }

    @Test("Single character difference")
    func testSingleCharacterDifference() {
        #expect(levenshteinDistance("cat", "bat") == 1)
        #expect(levenshteinDistance("hello", "hallo") == 1)
        #expect(levenshteinDistance("test", "text") == 1)
    }

    @Test("Insertion operations")
    func testInsertions() {
        #expect(levenshteinDistance("cat", "cats") == 1)
        #expect(levenshteinDistance("hello", "helloo") == 1)
        #expect(levenshteinDistance("a", "abc") == 2)
    }

    @Test("Deletion operations")
    func testDeletions() {
        #expect(levenshteinDistance("cats", "cat") == 1)
        #expect(levenshteinDistance("hello", "hell") == 1)
        #expect(levenshteinDistance("abc", "a") == 2)
    }

    @Test("Substitution operations")
    func testSubstitutions() {
        #expect(levenshteinDistance("cat", "bat") == 1)
        #expect(levenshteinDistance("abc", "def") == 3)
        #expect(levenshteinDistance("kitten", "sitten") == 1)
    }

    @Test("Complex transformations")
    func testComplexTransformations() {
        #expect(levenshteinDistance("kitten", "sitting") == 3)
        #expect(levenshteinDistance("saturday", "sunday") == 3)
        #expect(levenshteinDistance("intention", "execution") == 5)
    }

    @Test("Case sensitivity")
    func testCaseSensitivity() {
        #expect(levenshteinDistance("Hello", "hello") == 1)
        #expect(levenshteinDistance("TEST", "test") == 4)
        #expect(levenshteinDistance("CamelCase", "camelcase") == 2)
    }

    // MARK: - String Similarity Tests

    @Test("Identical strings have 1.0 similarity")
    func testIdenticalSimilarity() {
        #expect(stringSimilarity("hello", "hello") == 1.0)
        #expect(stringSimilarity("test", "test") == 1.0)
        #expect(stringSimilarity("", "") == 1.0)
    }

    @Test("Empty string similarity")
    func testEmptyStringSimilarity() {
        #expect(stringSimilarity("", "hello") == 0.0)
        #expect(stringSimilarity("hello", "") == 0.0)
        #expect(stringSimilarity("", "") == 1.0)
    }

    @Test("High similarity strings")
    func testHighSimilarity() {
        let similarity1 = stringSimilarity("hello", "hallo")
        #expect(similarity1 >= 0.8)

        let similarity2 = stringSimilarity("report.txt", "reprot.txt")
        #expect(similarity2 >= 0.8)

        let similarity3 = stringSimilarity("file1.txt", "file2.txt")
        #expect(similarity3 > 0.8)
    }

    @Test("Low similarity strings")
    func testLowSimilarity() {
        let similarity1 = stringSimilarity("abc", "xyz")
        #expect(similarity1 == 0.0)

        let similarity2 = stringSimilarity("hello", "world")
        #expect(similarity2 < 0.5)
    }

    @Test("Similarity range is between 0 and 1")
    func testSimilarityRange() {
        let testCases = [
            ("hello", "world"),
            ("abc", "def"),
            ("test", "text"),
            ("kitten", "sitting"),
            ("", "hello"),
            ("same", "same"),
        ]

        for (s1, s2) in testCases {
            let similarity = stringSimilarity(s1, s2)
            #expect(similarity >= 0.0)
            #expect(similarity <= 1.0)
        }
    }

    @Test("Similarity is symmetric")
    func testSimilaritySymmetry() {
        #expect(stringSimilarity("hello", "world") == stringSimilarity("world", "hello"))
        #expect(stringSimilarity("abc", "xyz") == stringSimilarity("xyz", "abc"))
        #expect(stringSimilarity("test", "text") == stringSimilarity("text", "test"))
    }

    @Test("Real-world filename examples")
    func testFilenameExamples() {
        // Common typos should have high similarity
        let typo1 = stringSimilarity("report.txt", "reprot.txt")
        #expect(typo1 >= 0.8)

        // Different versions should have high similarity
        let version = stringSimilarity("file_v1.txt", "file_v2.txt")
        #expect(version > 0.8)

        // Completely different files should have low similarity
        let different = stringSimilarity("readme.md", "config.json")
        #expect(different < 0.5)

        // Similar names with different extensions
        let extensionDiff = stringSimilarity("document.pdf", "document.txt")
        #expect(extensionDiff > 0.7)
    }

    @Test("Similarity calculation correctness")
    func testSimilarityCalculation() {
        // Distance of 1 on a 5-character string: 1.0 - 1/5 = 0.8
        #expect(stringSimilarity("hello", "hallo") == 0.8)

        // Distance of 1 on a 10-character string: 1.0 - 1/10 = 0.9
        #expect(stringSimilarity("helloworld", "halloworld") == 0.9)

        // Distance of 3 on a 3-character string: 1.0 - 3/3 = 0.0
        #expect(stringSimilarity("abc", "xyz") == 0.0)
    }
}

@Suite("Fuzzy Matching Tests")
struct FuzzyMatchingTests {

    @Test("No matches when threshold is too high")
    func testNoMatchesHighThreshold() async {
        let leftFiles: Set<String> = ["file1.txt", "file2.txt"]
        let rightFiles: Set<String> = ["completely_different.txt", "another.txt"]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.9
        )

        #expect(matches.isEmpty)
    }

    @Test("Exact matches with threshold 1.0")
    func testExactMatches() async {
        let leftFiles: Set<String> = ["file1.txt", "file2.txt"]
        let rightFiles: Set<String> = ["file1.txt", "file2.txt", "file3.txt"]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 1.0
        )

        #expect(matches.count == 2)
        #expect(matches["file1.txt"] == "file1.txt")
        #expect(matches["file2.txt"] == "file2.txt")
    }

    @Test("Fuzzy matches with typos")
    func testFuzzyMatchesTypos() async {
        let leftFiles: Set<String> = ["report.txt", "document.txt"]
        let rightFiles: Set<String> = ["reprot.txt", "documnet.txt"]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.8
        )

        #expect(matches.count == 2)
        #expect(matches["report.txt"] == "reprot.txt")
        #expect(matches["document.txt"] == "documnet.txt")
    }

    @Test("Best match is selected when multiple candidates exist")
    func testBestMatchSelection() async {
        let leftFiles: Set<String> = ["test.txt"]
        let rightFiles: Set<String> = ["test1.txt", "test.txt", "testing.txt"]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.8
        )

        // Should match the exact one, not the similar ones
        #expect(matches.count == 1)
        #expect(matches["test.txt"] == "test.txt")
    }

    @Test("Each right file can only match once")
    func testOneToOneMatching() async {
        let leftFiles: Set<String> = ["file1.txt", "file2.txt"]
        let rightFiles: Set<String> = ["file1.txt"]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.8
        )

        // Only one left file can match the right file
        #expect(matches.count == 1)
        #expect(matches["file1.txt"] == "file1.txt" || matches["file2.txt"] == "file1.txt")
    }

    @Test("Matches are based on filename only, not full path")
    func testFilenameOnlyMatching() async {
        let leftFiles: Set<String> = ["dir1/file.txt", "dir2/document.txt"]
        let rightFiles: Set<String> = ["otherdir/file.txt", "anotherdir/document.txt"]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 1.0
        )

        // Should match based on filename, not full path
        #expect(matches.count == 2)
        #expect(matches["dir1/file.txt"] == "otherdir/file.txt")
        #expect(matches["dir2/document.txt"] == "anotherdir/document.txt")
    }

    @Test("Lower threshold allows more fuzzy matches")
    func testThresholdEffect() async {
        let leftFiles: Set<String> = ["file_abc.txt"]
        let rightFiles: Set<String> = ["file_xyz.txt"]

        // High threshold - no match
        let strictMatches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.9
        )
        #expect(strictMatches.isEmpty)

        // Lower threshold - might match
        let lenientMatches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.5
        )
        #expect(lenientMatches.count <= 1)
    }

    @Test("Empty sets return empty matches")
    func testEmptySets() async {
        let emptyLeft: Set<String> = []
        let emptyRight: Set<String> = []
        let someFiles: Set<String> = ["file.txt"]

        #expect(
            await findFuzzyMatches(leftFiles: emptyLeft, rightFiles: emptyRight, threshold: 0.8)
                .isEmpty)
        #expect(
            await findFuzzyMatches(leftFiles: emptyLeft, rightFiles: someFiles, threshold: 0.8)
                .isEmpty)
        #expect(
            await findFuzzyMatches(leftFiles: someFiles, rightFiles: emptyRight, threshold: 0.8)
                .isEmpty)
    }

    @Test("Complex path matching")
    func testComplexPaths() async {
        let leftFiles: Set<String> = [
            "src/components/Header.tsx",
            "src/components/Footer.tsx",
        ]
        let rightFiles: Set<String> = [
            "src/components/Heeder.tsx",  // typo in Header
            "src/components/Footer.tsx",
        ]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.8
        )

        #expect(matches.count == 2)
        #expect(matches["src/components/Header.tsx"] == "src/components/Heeder.tsx")
        #expect(matches["src/components/Footer.tsx"] == "src/components/Footer.tsx")
    }

    @Test("Greedy algorithm behavior")
    func testGreedyMatching() async {
        // Tests that the algorithm greedily matches as it iterates
        let leftFiles: Set<String> = ["aaa.txt", "aab.txt"]
        let rightFiles: Set<String> = ["aaa.txt"]

        let matches = await findFuzzyMatches(
            leftFiles: leftFiles,
            rightFiles: rightFiles,
            threshold: 0.9
        )

        // Only one can match since there's only one right file
        #expect(matches.count == 1)
        #expect(matches.values.contains("aaa.txt"))
    }
}

// MARK: - Properties

/// Levenshtein distance and similarity against their definitions, on strings drawn so that
/// equal, close and unrelated pairs all occur. The small alphabets make shared characters
/// likely; "é" also comes as "e" plus a combining accent, which is the same `Character`.
@Suite("String distance properties", .hegel)
struct StringDistanceProperties {
    static let text: Gen<String> = .oneOf(
        .string(of: .characters("ab"), count: 0...8),
        .string(of: .characters("abé\u{301}e"), count: 0...12),
        .string(count: 0...24)
    )

    /// The distance is the textbook edit distance, computed here with the full matrix, for
    /// both the `String` and the `[Character]` overload.
    @Test(.hegel(testCases: 1_000))
    func distanceMatchesTheFullMatrix() throws {
        try property { tc in
            let a = try tc.draw(Self.text, named: "a")
            let b = try tc.draw(Self.text, named: "b")
            let expected = Self.editDistance(Array(a), Array(b))
            #expect(levenshteinDistance(a, b) == expected)
            #expect(levenshteinDistance(Array(a), Array(b)) == expected)
        }
    }

    /// Applying `k` single-character edits never makes two character sequences more than `k`
    /// apart: the distance is the fewest edits, so any sequence of edits is an upper bound.
    /// The edited characters are compared as they are, not joined into a `String` first,
    /// which can merge them into fewer characters.
    @Test(.hegel(testCases: 1_000))
    func editsBoundTheDistance() throws {
        try property(
            examples: [
                // Deleting the line break joins "a" and the accent into one character, so the
                // joined text was 3 edits away after 1
                ["original": "a\n\u{301}", "edits": [Edit.delete(at: 1)]]
            ],
            reaching: ["edits cancelled out", "joining would merge characters"]
        ) { tc in
            let original = try tc.draw(Self.text, named: "original")
            let edits = try tc.draw(.array(of: Self.edit, count: 0...6), named: "edits")
            var characters = Array(original)
            for edit in edits {
                edit.apply(to: &characters)
            }
            let distance = levenshteinDistance(Array(original), characters)
            #expect(distance <= edits.count)
            if !edits.isEmpty, distance < edits.count {
                try tc.event("edits cancelled out")
            }
            if Array(String(characters)) != characters {
                try tc.event("joining would merge characters")
            }
        }
    }

    /// Distance is a metric on character sequences: zero exactly for equal ones, symmetric, and
    /// obeying the triangle inequality.
    @Test(.hegel(testCases: 1_000))
    func distanceIsAMetric() throws {
        try property(reaching: ["equal strings"]) { tc in
            let a = try tc.draw(Self.text, named: "a")
            let b = try tc.draw(Self.text, named: "b")
            let c = try tc.draw(Self.text, named: "c")
            #expect((levenshteinDistance(a, b) == 0) == (Array(a) == Array(b)))
            #expect(levenshteinDistance(a, b) == levenshteinDistance(b, a))
            #expect(
                levenshteinDistance(a, c) <= levenshteinDistance(a, b) + levenshteinDistance(b, c))
            if Array(a) == Array(b) {
                try tc.event("equal strings")
            }
        }
    }

    /// Similarity is `(longer length - distance) / longer length`, exactly, so it is between
    /// 0 and 1 and is 1 only for equal strings.
    @Test(.hegel(testCases: 1_000))
    func similarityFollowsTheDistance() throws {
        try property { tc in
            let a = try tc.draw(Self.text, named: "a")
            let b = try tc.draw(Self.text, named: "b")
            let (left, right) = (Array(a), Array(b))
            let similarity = stringSimilarity(a, b)
            let longer = max(left.count, right.count)

            #expect(stringSimilarity(left, right) == similarity)
            #expect((0.0...1.0).contains(similarity))
            #expect((similarity == 1.0) == (left == right))
            if longer > 0 {
                let distance = levenshteinDistance(left, right)
                #expect(similarity == Double(longer - distance) / Double(longer))
            }
        }
    }

    /// A pair exactly as alike as a threshold written as a decimal, such as 1 of 5 characters
    /// at 0.2 or 3 of 15, meets that threshold, and a pair one edit less alike does not.
    /// Names up to 1,000 characters make each case slow, so it runs fewer cases.
    @Test(.hegel(testCases: 300))
    func aPairExactlyAtTheThresholdMeetsIt() throws {
        // 1 - 4 / 5 is 0.19999999999999996, which fell short of 0.2
        try property(
            examples: [["base": 5, "scale": 1, "differing": 4]],
            reaching: ["a scaled length"]
        ) { tc in
            // Lengths whose ratios are short decimals, and their multiples, which give the
            // same ratios from other lengths
            let base = try tc.draw(
                .element(of: [1, 2, 4, 5, 8, 10, 16, 20, 25, 40, 50, 100]), named: "base")
            let scale = try tc.draw(.int(in: 1...10), named: "scale")
            let differing = try tc.draw(.int(in: 0...base), named: "differing")
            let (length, distance) = (base * scale, differing * scale)
            let same = String(repeating: "a", count: length)
            let other =
                String(repeating: "b", count: distance)
                + String(repeating: "a", count: length - distance)
            let written = "\(Decimal(length - distance) / Decimal(length))"
            let threshold = try #require(Double(written))

            #expect(stringSimilarity(same, other) >= threshold, "\(written)")
            if distance < length {
                let lessAlike =
                    String(repeating: "b", count: distance + 1)
                    + String(repeating: "a", count: length - distance - 1)
                #expect(stringSimilarity(same, lessAlike) < threshold, "\(written)")
            }
            if scale > 1 { try tc.event("a scaled length") }
        }
    }

    /// The distance with a limit is the distance when that is within the limit, and nil when
    /// it is past it, for limits around the distance. The characters become numbers as fuzzy
    /// matching numbers them, so "é" in either form is one number. The row kept from one
    /// pair to the next starts each pair afresh: the pair before used it the other way round.
    @Test(.hegel(testCases: 1_000))
    func boundedDistanceIsTheDistanceWithinTheLimit() throws {
        try property(
            // The distance is on the last cell of the band: "b" with a character on each side
            examples: [["a": "b", "b": "aba", "limit": 2]],
            reaching: ["within the limit", "exactly at the limit", "past the limit"]
        ) { tc in
            let a = Array(try tc.draw(Self.text, named: "a"))
            let b = Array(try tc.draw(Self.text, named: "b"))
            let distance = levenshteinDistance(a, b)
            let limit = try tc.draw(
                .oneOf(
                    .int(in: -1...(max(a.count, b.count) + 2)),
                    .int(in: max(-1, distance - 2)...(distance + 2))),
                named: "limit")
            let (left, right) = Self.numbered(a, b)
            let expected = distance <= limit ? distance : nil

            var row: [Int] = []
            #expect(levenshteinDistance(right[...], left[...], limit: limit, row: &row) == expected)
            #expect(levenshteinDistance(left[...], right[...], limit: limit, row: &row) == expected)

            if distance < limit { try tc.event("within the limit") }
            if distance == limit { try tc.event("exactly at the limit") }
            if distance > limit, limit >= 0 { try tc.event("past the limit") }
        }
    }

    /// The bit-parallel distance is the distance when that is within the limit, and nil when
    /// it is past it, for patterns of 1 to 64 characters: one, and 64, whose last character
    /// takes the word's top bit. The masks come from the pattern alone, as fuzzy matching
    /// builds them. Texts run past 64 characters, and the early stop must not cut a text off
    /// that still comes back within the limit.
    @Test(.hegel(testCases: 1_000))
    func bitParallelDistanceIsTheDistanceWithinTheLimit() throws {
        try property(
            examples: [
                ["pattern": Array(repeating: 1, count: 64), "text": [Int](), "limit": 64],
                ["pattern": [0], "text": Array(repeating: 0, count: 80), "limit": 79],
            ],
            reaching: [
                "within the limit", "exactly at the limit", "past the limit",
                "a pattern of 64 characters", "a text past 64 characters",
            ]
        ) { tc in
            let pattern = try tc.draw(
                .oneOf(
                    .array(of: .int(in: 0...2), count: 1...64),
                    .array(of: .int(in: 0...40), count: 1...64),
                    .array(of: .int(in: 0...2), count: 60...64)),
                named: "pattern")
            let text = try tc.draw(
                .oneOf(
                    .array(of: .int(in: 0...2), count: 0...90),
                    .array(of: .int(in: 0...40), count: 0...90),
                    .array(of: .int(in: 0...2), count: 55...90)),
                named: "text")
            let character = { (number: Int) in Character(UnicodeScalar(UInt8(48 + number))) }
            let distance = levenshteinDistance(pattern.map(character), text.map(character))
            let limit = try tc.draw(
                .oneOf(
                    .int(in: -1...(max(pattern.count, text.count) + 2)),
                    .int(in: max(-1, distance - 2)...(distance + 2))),
                named: "limit")

            var masks = [UInt64](repeating: 0, count: 41)
            for (position, number) in pattern.enumerated() {
                masks[number] |= 1 << position
            }
            let found = masks.withUnsafeBufferPointer { masks in
                text.map(Int32.init).withUnsafeBufferPointer { text in
                    bitParallelDistance(
                        patternLength: pattern.count, masks: masks, text: text, limit: limit)
                }
            }
            #expect(found == (distance <= limit ? distance : nil))

            if distance < limit { try tc.event("within the limit") }
            if distance == limit { try tc.event("exactly at the limit") }
            if distance > limit, limit >= 0 { try tc.event("past the limit") }
            if pattern.count == 64 { try tc.event("a pattern of 64 characters") }
            if text.count > 64 { try tc.event("a text past 64 characters") }
        }
    }

    /// The fewest edits the character counts give are how many characters one name has more
    /// of than the other, on the side with more, counting characters whose numbers share the
    /// last 5 bits as one. That is never more than the distance, so no pair alike enough is
    /// ruled out. A name past `longestName` gets no bound. Long names of few characters fill
    /// a count up to the 7 bits it has.
    @Test(.hegel(testCases: 1_000))
    func characterCountsNeverExceedTheDistance() throws {
        try property(
            examples: [
                ["a": Array(repeating: 3, count: 127), "b": [Int]()],
                ["a": Array(repeating: 3, count: 128), "b": [Int]()],
            ],
            reaching: [
                "a bound as large as the distance", "characters that share a group",
                "a name too long to count",
            ]
        ) { tc in
            let name: Gen<[Int]> = .oneOf(
                .array(of: .int(in: 0...70), count: 0...30),
                .array(of: .int(in: 0...3), count: 100...130)
            )
            let a = try tc.draw(name, named: "a")
            let b = try tc.draw(name, named: "b")
            let bound = CharacterCounts(a.map(Int32.init))
                .fewestEdits(to: CharacterCounts(b.map(Int32.init)))

            #expect(
                bound
                    == CharacterCounts(b.map(Int32.init))
                    .fewestEdits(to: CharacterCounts(a.map(Int32.init))))
            let longest = CharacterCounts.longestName
            if a.count > longest || b.count > longest {
                #expect(bound == 0)
                try tc.event("a name too long to count")
                return
            }
            var difference: [Int: Int] = [:]
            for code in a { difference[code & 31, default: 0] += 1 }
            for code in b { difference[code & 31, default: 0] -= 1 }
            let more = difference.values.filter { $0 > 0 }.reduce(0, +)
            let fewer = -difference.values.filter { $0 < 0 }.reduce(0, +)
            #expect(bound == max(more, fewer))

            // Numbers as distinct ASCII characters, none of which join another
            let characters = { (codes: [Int]) in
                codes.map { Character(Unicode.Scalar(UInt8(48 + $0))) }
            }
            let distance = levenshteinDistance(characters(a), characters(b))
            #expect(bound <= distance)

            if bound > 0, bound == distance {
                try tc.event("a bound as large as the distance")
            }
            if Set(a + b).count > Set((a + b).map { $0 & 31 }).count {
                try tc.event("characters that share a group")
            }
        }
    }

    /// Two character sequences as numbers, one for each distinct `Character`
    static func numbered(_ a: [Character], _ b: [Character]) -> ([Int32], [Int32]) {
        var codes: [Character: Int32] = [:]
        func number(_ characters: [Character]) -> [Int32] {
            characters.map { character in
                if let code = codes[character] { return code }
                codes[character] = Int32(codes.count)
                return Int32(codes.count - 1)
            }
        }
        return (number(a), number(b))
    }

    /// For each length, the edit limit is the most edits at which a pair that long is still
    /// alike enough, and -1 when none is: every distance up to it meets the threshold and
    /// every one past it does not. Thresholds include exact ratios of short lengths, where
    /// rounding decides.
    @Test(.hegel(testCases: 500))
    func editLimitsAreTheLastDistanceAlikeEnough() throws {
        try property(reaching: ["a ratio threshold", "a length with no limit"]) { tc in
            let longest = try tc.draw(.int(in: 0...60), named: "longest")
            let ratio = Hegel.zip(Gen.int(in: 0...60), Gen.int(in: 1...60)).map { alike, length in
                Double(min(alike, length)) / Double(length)
            }
            let threshold = try tc.draw(
                .oneOf(FuzzyPairProperties.threshold, ratio), named: "threshold")
            let limits = editLimits(upTo: longest, threshold: threshold)

            #expect(limits.count == longest + 1)
            for (length, limit) in limits.enumerated() {
                let wrong = (0...length).filter { distance in
                    (distance <= limit)
                        != (similarity(distance: distance, maxLength: length) >= threshold)
                }
                #expect(limit >= -1 && limit <= length && wrong.isEmpty, "length \(length)")
                if limit == -1 { try tc.event("a length with no limit") }
            }
            if threshold > 0, threshold < 1, threshold * 3600 == (threshold * 3600).rounded() {
                try tc.event("a ratio threshold")
            }
        }
    }

    /// One single-character edit
    enum Edit: Sendable, CustomStringConvertible {
        case insert(at: Int, Character)
        case delete(at: Int)
        case substitute(at: Int, Character)

        /// Positions are taken modulo the length, so every drawn edit applies
        func apply(to characters: inout [Character]) {
            switch self {
                case .insert(let position, let character):
                    characters.insert(character, at: position % (characters.count + 1))
                case .delete(let position):
                    if !characters.isEmpty {
                        characters.remove(at: position % characters.count)
                    }
                case .substitute(let position, let character):
                    if !characters.isEmpty {
                        characters[position % characters.count] = character
                    }
            }
        }

        var description: String {
            switch self {
                case .insert(let position, let character): "insert(\(position), \(character))"
                case .delete(let position): "delete(\(position))"
                case .substitute(let position, let character):
                    "substitute(\(position), \(character))"
            }
        }
    }

    static let edit: Gen<Edit> = {
        let position = Gen.int(in: 0...30)
        // A lone accent and a line break, so edits can also join or split characters
        let character = Gen.character(of: .characters("abé\u{301}\n"))
        return .oneOf(
            Hegel.zip(position, character).map { Edit.insert(at: $0, $1) },
            position.map { Edit.delete(at: $0) },
            Hegel.zip(position, character).map { Edit.substitute(at: $0, $1) }
        )
    }()

    /// Wagner–Fischer with the whole matrix
    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        var matrix = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { matrix[i][0] = i }
        for j in 0...b.count { matrix[0][j] = j }
        for i in stride(from: 1, through: a.count, by: 1) {
            for j in stride(from: 1, through: b.count, by: 1) {
                matrix[i][j] = min(
                    matrix[i - 1][j] + 1,
                    matrix[i][j - 1] + 1,
                    matrix[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
        }
        return matrix[a.count][b.count]
    }
}
