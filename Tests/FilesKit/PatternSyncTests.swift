import Foundation
import HegelTesting
import Testing

@testable import FilesKit

/// Two directories for one test, removed when it ends
struct Sides {
    let left: URL
    let right: URL

    var leftPath: String { left.path(percentEncoded: false) }
    var rightPath: String { right.path(percentEncoded: false) }

    static func with<Value>(
        left: [String: Data], right: [String: Data] = [:],
        _ body: (Sides) async throws -> Value
    ) async throws -> Value {
        let sides = Sides(
            left: try TestHelpers.createTestDirectory(data: left),
            right: try TestHelpers.createTestDirectory(data: right))
        defer {
            try? TestHelpers.cleanupTestDirectory(sides.left)
            try? TestHelpers.cleanupTestDirectory(sides.right)
        }
        return try await body(sides)
    }

    func compare(
        _ patterns: PathPatterns, _ mode: IncludeOnlyInRight = .all, ignore: [String] = [],
        matchPrecision: Double = 1
    ) async throws -> DirectoryDifference {
        try await directoryDifference(
            left: leftPath, right: rightPath, includeOnlyInRight: mode,
            ignore: Ignore(patterns: ignore), matchPrecision: matchPrecision, patterns: patterns
        ).get()
    }

    static func collect(_ stream: AsyncStream<OperationResult>) async -> [OperationResult] {
        var results: [OperationResult] = []
        for await result in stream {
            results.append(result)
        }
        return results
    }

    /// The result of each operation, failures too
    func sync(
        _ patterns: PathPatterns, deletions: Bool = false, showMoreRight: Bool = false,
        dryRun: Bool = false, ignore: [String] = [], matchPrecision: Double = 1
    ) async -> [OperationResult] {
        let stream = await directorySync(
            left: leftPath, right: rightPath, mode: .oneWay, deletions: deletions,
            allowEmptySource: true,
            showMoreRight: showMoreRight, dryRun: dryRun, ignore: Ignore(patterns: ignore),
            matchPrecision: matchPrecision, patterns: patterns)
        return await Self.collect(stream)
    }
}

extension PathPatterns {
    static func image(_ pattern: String) throws -> PathPatterns {
        PathPatterns([try PathPattern.parse(pattern, for: .image).get()])
    }
}

@Suite("Patterns in compare and sync")
struct PatternSyncTests {
    static let march = Photo(date: "2026:03:04 05:06:07", make: "Canon", pixels: "march")
    static let april = Photo(date: "2026:04:05 06:07:08", make: "Nikon", pixels: "april")
    static let undated = Photo(make: "Canon", pixels: "undated")

    @Test("A copy goes where its tags say, and a compare then finds no difference")
    func copyThenCompare() async throws {
        let patterns = try PathPatterns.image("{year}/{month}/{file}")
        let left = [
            "DCIM/IMG_1.JPG": Self.march.data, "DCIM/IMG_2.JPG": Self.april.data,
            "DCIM/notes.txt": Data("notes".utf8),
        ]
        try await Sides.with(left: left) { sides in
            let before = try await sides.compare(patterns)
            #expect(before.onlyInLeft == Set(left.keys))
            #expect(before.rightPath(for: "DCIM/IMG_1.JPG") == "2026/03/IMG_1.JPG")
            #expect(before.rightPath(for: "DCIM/notes.txt") == "DCIM/notes.txt")

            let results = await sides.sync(patterns)
            #expect(results.failed == 0)
            #expect(
                try TestHelpers.contents(of: sides.right) == [
                    "2026/03/IMG_1.JPG": Self.march.data, "2026/04/IMG_2.JPG": Self.april.data,
                    "DCIM/notes.txt": Data("notes".utf8),
                ])
            let copy = results.operations.first { $0.relativePath == "DCIM/IMG_1.JPG" }
            #expect(copy?.newPath == "2026/03/IMG_1.JPG")
            #expect(results.operations.first { $0.relativePath.hasSuffix("txt") }?.newPath == nil)

            for mode in [IncludeOnlyInRight.all, .none, .leafFoldersOnly] {
                let after = try await sides.compare(patterns, mode)
                #expect(!after.hasDifferences, "\(mode)")
                #expect(after.common == Set(left.keys))
                #expect(after.matches["DCIM/IMG_1.JPG"] == "2026/03/IMG_1.JPG")
            }
            #expect(await sides.sync(patterns).isEmpty)
        }
    }

    @Test("Files with no path of their own are skipped, each with its reason")
    func skips() async throws {
        let patterns = try PathPatterns.image("{year}/{file}")
        let left = [
            "undated.jpg": Self.undated.data, "damaged.jpg": Photo.damaged,
            "text.jpg": Data("text".utf8), "ignored.jpg": Self.march.data,
        ]
        try await Sides.with(left: left) { sides in
            let ignore = ["2026/ignored.jpg"]
            let diff = try await sides.compare(patterns, ignore: ignore)
            #expect(!diff.hasDifferences)
            #expect(diff.skipped == Set(left.keys))
            #expect(
                diff.skipReasons.mapValues(\.description) == [
                    "undated.jpg": "no value for {year}", "damaged.jpg": "its tags are damaged",
                    "text.jpg": "its content is not in a supported format",
                    "ignored.jpg": "an ignore pattern matches its new path 2026/ignored.jpg",
                ])
            let results = await sides.sync(patterns, ignore: ignore)
            #expect(results.operations.allSatisfy { $0.type == .skip })
            #expect(
                Set(results.operations.compactMap(\.reason))
                    == Set(diff.skipReasons.values.map(\.description)))
            #expect(try TestHelpers.contents(of: sides.right).isEmpty)
        }
    }

    @Test("A pattern that needs no tags reads none, so a damaged file gets a path too")
    func noTagsNeeded() async throws {
        try await Sides.with(left: ["a/damaged.jpg": Photo.damaged]) { sides in
            let diff = try await sides.compare(try .image("Photos/{file}"))
            #expect(diff.newPaths == ["a/damaged.jpg": "Photos/damaged.jpg"])
        }
    }

    @Test("A different file at the new path stays, and the copy is skipped")
    func taken() async throws {
        let patterns = try PathPatterns.image("{year}/{file}")
        let right = ["2026/a.jpg": Self.april.data]
        try await Sides.with(left: ["a.jpg": Self.march.data], right: right) { sides in
            let diff = try await sides.compare(patterns)
            #expect(diff.modified == ["a.jpg"])
            for deletions in [false, true] {
                let results = await sides.sync(patterns, deletions: deletions)
                #expect(results.operations.map(\.type) == [.skip])
                #expect(
                    results.operations.first?.reason
                        == "its new path 2026/a.jpg is taken by a different file")
                let contents = try TestHelpers.contents(of: sides.right)
                #expect(contents == right)
            }
        }
    }

    @Test("Of two files that get one path, the first has it and the other says why it was skipped")
    func onePath() async throws {
        let patterns = try PathPatterns.image("{year}/{file}")
        let left = [
            "1/a.jpg": Self.march.data, "2/a.jpg": Self.april.data, "3/a.jpg": Self.march.data,
        ]
        try await Sides.with(left: left) { sides in
            let results = await sides.sync(patterns)
            #expect(try TestHelpers.contents(of: sides.right) == ["2026/a.jpg": Self.march.data])
            let reasons = Dictionary(
                uniqueKeysWithValues: results.operations.map { ($0.relativePath, $0.reason) })
            #expect(
                reasons == [
                    "1/a.jpg": nil,
                    "2/a.jpg": "its new path 2026/a.jpg is taken by 1/a.jpg, a different file",
                    "3/a.jpg": "the same as 1/a.jpg, which has the new path 2026/a.jpg",
                ])
            // Now each is compared with the file that is there
            let after = try await sides.compare(patterns)
            #expect(after.common == ["1/a.jpg", "3/a.jpg"])
            #expect(after.modified == ["2/a.jpg"])
        }
    }

    @Test("Names that differ in case are one name where the volume says so")
    func caseOfNames() async throws {
        let patterns = try PathPatterns.image("{file}")
        let left = ["1/a.jpg": Self.march.data, "2/A.jpg": Self.april.data]
        try await Sides.with(left: left) { sides in
            let ignoresCase = pathconf(sides.rightPath, 11) == 0
            let results = await sides.sync(patterns)
            #expect(results.failed == 0)
            let copies = results.operations.filter { $0.type == .copy }
            #if canImport(Darwin)
            #expect(copies.count == (ignoresCase ? 1 : 2))
            #else
            #expect(copies.count == 2)
            #endif
        }
    }

    @Test("A mirror keeps a file whose new path is another spelling of the name it has")
    func spellings() async throws {
        let patterns = try PathPatterns.image("{make}/{file}")
        let files = ["canon/a.jpg": Self.march.data, "canon/a.xmp": Data("a".utf8)]
        try await Sides.with(left: files, right: files) { sides in
            // On a volume that tells case apart, the mirror moves the photo to Canon
            let first = await sides.sync(patterns, deletions: true)
            #expect(first.failed == 0)
            let after = try TestHelpers.contents(of: sides.right)
            #expect(Set(after.values) == Set(files.values))
            let second = await sides.sync(patterns, deletions: true)
            #expect(second.isEmpty)
        }
        // The photo is copied first and makes the folder, in the pattern's spelling
        let apart = ["a/a.jpg": Self.march.data, "canon/a.xmp": Data("a".utf8)]
        try await Sides.with(left: apart) { sides in
            for _ in 1...2 {
                #expect(await sides.sync(patterns, deletions: true).failed == 0)
            }
            let third = await sides.sync(patterns, deletions: true)
            #expect(third.isEmpty)
        }
    }

    @Test("A mirror deletes what no file maps to, but nothing if a new path is unknown")
    func deletions() async throws {
        let patterns = try PathPatterns.image("{year}/{file}")
        let right = ["2026/a.jpg": Self.march.data, "2025/old.jpg": Self.april.data]
        try await Sides.with(left: ["x/a.jpg": Self.march.data], right: right) { sides in
            try Self.undated.data.write(to: sides.left.appendingPathComponent("undated.jpg"))
            let kept = await sides.sync(patterns, deletions: true)
            #expect(kept.operations.allSatisfy { $0.type == .skip })
            #expect(
                kept.operations.first { $0.relativePath == "." }?.reason
                    == "nothing is deleted, because the new path of 1 skipped item(s) is unknown: "
                    + "1 file(s) only in the destination stay")
            #expect(try TestHelpers.contents(of: sides.right) == right)

            try FileManager.default.removeItem(at: sides.left.appendingPathComponent("undated.jpg"))
            let deleted = await sides.sync(patterns, deletions: true)
            #expect(deleted.operations.map(\.relativePath) == ["2025/old.jpg"])
            #expect(
                try TestHelpers.contents(of: sides.right) == ["2026/a.jpg": Self.march.data])
        }
    }

    @Test("A file that a pattern names is no fuzzy match")
    func fuzzy() async throws {
        let patterns = try PathPatterns.image("{year}/{file}")
        let right = ["2026/IMG_2.jpg": Self.april.data, "notes-1.txt": Data("a".utf8)]
        let left = ["IMG_1.jpg": Self.march.data, "notes-2.txt": Data("a".utf8)]
        try await Sides.with(left: left, right: right) { sides in
            for mode in [IncludeOnlyInRight.all, .none, .leafFoldersOnly] {
                let diff = try await sides.compare(patterns, mode, matchPrecision: 0.5)
                #expect(diff.onlyInLeft.contains("IMG_1.jpg"), "\(mode)")
                #expect(diff.matches["IMG_1.jpg"] == nil, "\(mode)")
            }
            let diff = try await sides.compare(patterns, matchPrecision: 0.5)
            #expect(diff.matches == ["notes-2.txt": "notes-1.txt"])
            #expect(diff.onlyInRight == ["2026/IMG_2.jpg"])
        }
    }

    @Test("Two-way sync refuses patterns before it changes a file")
    func twoWay() async throws {
        let patterns = try PathPatterns.image("{year}/{file}")
        try await Sides.with(left: ["a.jpg": Self.march.data]) { sides in
            let stream = await directorySync(
                left: sides.leftPath, right: sides.rightPath,
                mode: .twoWay(conflictResolution: .keepNewest), patterns: patterns)
            let results = await Sides.collect(stream)
            #expect(results.count == 1)
            #expect(results.failed == 1)
            let contents = try TestHelpers.contents(of: sides.right)
            #expect(contents.isEmpty)
        }
    }

    @Test("A snapshot keeps new paths and reasons, and one without them still reads")
    func snapshots() async throws {
        let left = ["a.jpg": Self.march.data, "b.jpg": Self.undated.data]
        try await Sides.with(left: left) { sides in
            let diff = try await sides.compare(try .image("{year}/{file}"))
            let read = try JSONDecoder().decode(
                DirectoryDifference.self, from: JSONEncoder().encode(diff))
            #expect(read.newPaths == ["a.jpg": "2026/a.jpg"])
            #expect(read.skipReason(for: "b.jpg").description == "no value for {year}")

            let old = """
                {"onlyInLeft":[],"onlyInRight":[],"common":[],"modified":[],"skipped":["link"]}
                """
            let difference = try JSONDecoder().decode(
                DirectoryDifference.self, from: Data(old.utf8))
            #expect(difference.newPaths.isEmpty)
            #expect(difference.skipReason(for: "link") == .notFileOrFolder)
        }
    }
}

// MARK: - Properties

@Suite("Patterns in compare and sync properties", .hegel)
struct PatternSyncProperties {
    /// A left file: a photo with few different tags, so that many get one path, a damaged one,
    /// or a file of another kind
    enum Item: Sendable {
        case photo(Photo)
        case damaged
        case text(String)

        var data: Data {
            switch self {
                case .photo(let photo): photo.data
                case .damaged: Photo.damaged
                case .text(let text): Data(text.utf8)
            }
        }
    }

    static let photo: Gen<Photo> = Hegel.zip(
        .element(of: [
            nil, "2025:01:02 03:04:05", "2026:03:04 05:06:07", "0000:00:00 00:00:00",
        ]),
        .element(of: [nil, "Canon", "canon", "../x", ".files"]), .element(of: ["1", "2"])
    ).map { Photo(date: $0, make: $1, pixels: $2) }

    static let left: Gen<[String: Item]> = Gen { tc in
        let folder = Gen<String>.element(of: ["", "a/", "b/", "2026/", "canon/"])
        let items = Gen<(String, Item)>.oneOf(
            Hegel.zip(folder, .element(of: ["x.jpg", "y.jpg", "z.JPG"]), photo)
                .map { ($0 + $1, .photo($2)) },
            Hegel.zip(folder, .element(of: ["x.jpg", "bad.jpg"])).map { ($0 + $1, .damaged) },
            Hegel.zip(folder, .element(of: ["n.txt", "m.txt"]), .element(of: ["1", "2"]))
                .map { ($0 + $1, .text($2)) })
        let files = Dictionary(try tc.draw(.array(of: items, count: 0...7))) { first, _ in first }
        // Two photos with one name and the same tags, which the draws above give too rarely.
        // They are one photo twice, or two different photos for one new path.
        guard try tc.draw(.bool(probability: 0.3)) else { return files }
        let name = try tc.draw(.element(of: ["x.jpg", "y.jpg"]))
        let first = try tc.draw(photo)
        var second = first
        second.pixels = try tc.draw(.element(of: ["1", "2"]))
        return files.merging(["a/\(name)": .photo(first), "again/\(name)": .photo(second)]) { $1 }
    }

    /// Files that are on the right before, some of them where a pattern leads. No two names
    /// differ only in case, as they can be one file.
    static let right: Gen<[String: Data]> = Gen { tc in
        let path = Gen<String>.element(of: [
            "2026/x.jpg", "2025/y.jpg", "Canon/x.jpg", "canon/x.jpg", "x.jpg", "a/x.jpg",
            "a/n.txt", "old/o.txt", "2026/old.jpg",
        ])
        let content = Gen<Data>.oneOf(
            photo.map(\.data), Gen<String>.element(of: ["1", "2"]).map { Data($0.utf8) })
        let files = try tc.draw(.array(of: Hegel.zip(path, content), count: 0...4))
        let byName = Dictionary(files.map { ($0.lowercased(), ($0, $1)) }) { first, _ in first }
        return Dictionary(byName.values.map { ($0.0, $0.1) }) { first, _ in first }
    }

    /// The new path of an item by a second, simpler reading of the pattern: nil if its kind has
    /// no pattern, and a failure if it gets none
    static func newPath(_ item: Item, _ path: String, _ pattern: String) -> Result<
        String, SkipReason
    >? {
        let name = String(path.split(separator: "/").last ?? "")
        switch item {
            case .text: return nil
            case .damaged: return .failure(.unreadable(.damaged))
            case .photo(let photo):
                let year = photo.date.flatMap { $0.hasPrefix("0") ? nil : String($0.prefix(4)) }
                let make = photo.make.map {
                    $0 == "../x" ? "_._x" : $0 == ".files" ? "_files" : $0
                }
                let folder =
                    switch pattern {
                        case "{year}/{file}": year
                        case "{make}/{file}": make
                        default: year ?? make ?? "None"
                    }
                return folder.map { .success("\($0)/\(name)") }
                    ?? .failure(.noValue(MissingTags(tags: [])))
        }
    }

    /// For any files on both sides, a copy or a mirror leaves the left as it was and never
    /// changes a file that is at a pattern's path, whatever it holds. Every photo that was not
    /// skipped is then on the right at its new path, a compare finds only the files whose
    /// names were taken, and a second run copies nothing. A mirror deletes nothing if a new
    /// path is unknown, and otherwise leaves only files that some left file maps to. Files
    /// without a pattern settle in one run only if names have to match exactly: a copy can give
    /// a file that was paired by a similar name another partner in the next run.
    @Test(.hegel(testCases: 600))
    func syncIsSafeAndSettles() async throws {
        try await property(
            reaching: [
                "copied", "taken on the right", "taken by a left file", "same content",
                "unknown path", "mirror", "mirror stopped",
            ]
        ) { tc in
            let left = try tc.draw(Self.left, named: "left")
            let right = try tc.draw(Self.right, named: "right")
            let pattern = try tc.draw(
                .element(of: ["{year}/{file}", "{make}/{file}", "{year|make|\"None\"}/{file}"]),
                named: "pattern")
            let deletions = try tc.draw(.bool(), named: "deletions")
            let showMoreRight = try tc.draw(.bool(), named: "show more right")
            let precision = try tc.draw(.element(of: [1, 0.6]), named: "precision")
            let patterns = try PathPatterns.image(pattern)

            try await Sides.with(left: left.mapValues(\.data), right: right) { sides in
                let results = await sides.sync(
                    patterns, deletions: deletions, showMoreRight: showMoreRight,
                    matchPrecision: precision)
                let after = try TestHelpers.contents(of: sides.right)
                let leftAfter = try TestHelpers.contents(of: sides.left)
                #expect(leftAfter == left.mapValues(\.data))

                // Names in lower case if the volume takes two cases as one
                let fold = Trees.key
                var mapped: Set<String> = []
                var isUnknown = false
                for (path, item) in left {
                    switch Self.newPath(item, path, pattern) {
                        case nil: mapped.insert(fold(path))
                        case .failure: isUnknown = true
                        case .success(let newPath):
                            mapped.insert(fold(newPath))
                            let there = after.filter { fold($0.key) == fold(newPath) }
                            #expect(!there.isEmpty, "\(path) is not at \(newPath)")
                    }
                }
                let patternPaths = Set(
                    left.compactMap { path, item in
                        (try? Self.newPath(item, path, pattern)?.get()).map(fold)
                    })
                for (path, content) in right {
                    if patternPaths.contains(fold(path)) {
                        #expect(after[path] == content, "\(path) changed")
                    } else if after[path] == nil {
                        #expect(deletions && !isUnknown, "\(path) is gone")
                    }
                }
                if deletions, !isUnknown {
                    #expect(Set(after.keys.map(fold)) == mapped)
                }

                let again = await sides.sync(
                    patterns, deletions: deletions, dryRun: true, matchPrecision: precision)
                #expect(again.failed == 0)
                let settles = { (hasPattern: Bool) in hasPattern || precision == 1 }
                #expect(
                    again.operations.allSatisfy {
                        $0.type == .skip || !settles($0.newPath != nil)
                    })
                let diff = try await sides.compare(patterns, .none, matchPrecision: precision)
                #expect(diff.onlyInLeft.isEmpty)
                #expect(
                    diff.modified.allSatisfy { diff.newPaths[$0] != nil || !settles(false) })

                for operation in results.operations {
                    if operation.type == .copy, operation.newPath != nil { try tc.event("copied") }
                    let reason = operation.reason ?? ""
                    if reason.contains("taken by a different") {
                        try tc.event("taken on the right")
                    }
                    if reason.contains(", a different file") {
                        try tc.event("taken by a left file")
                    }
                    if reason.contains("the same as") { try tc.event("same content") }
                    if operation.relativePath == "." { try tc.event("mirror stopped") }
                }
                if isUnknown { try tc.event("unknown path") }
                if deletions, !isUnknown { try tc.event("mirror") }
            }
        }
    }
}
