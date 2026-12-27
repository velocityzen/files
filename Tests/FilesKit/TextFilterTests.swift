import Foundation
import Hegel
import HegelTesting
import MusicTags
import Testing

@testable import FilesKit

@Suite("Filters for texts")
struct TextFilterTests {
    private static let file = MediaFile(
        name: "Rip_One.mp3", modificationDate: nil,
        tags: .music(
            MusicTags(title: "Hope, Up and Down", artist: "The AC/DC", album: "e\u{301}👍🏽x")))

    @Test(
        "Each filter changes the text, from left to right",
        arguments: [
            ("{artist:first(1)}", "T"), ("{artist:first(200)}", "The AC_DC"),
            ("{file:last(3)}", "One"), ("{album:first(2)}", "\u{E9}👍🏽"), ("{album:last(2)}", "👍🏽x"),
            ("{title:truncate(17)}", "Hope, Up and Down"), ("{title:truncate(16)}", "Hope, Up and"),
            ("{title:truncate(12)}", "Hope, Up and"), ("{title:truncate(11)}", "Hope, Up"),
            ("{title:truncate(3)}", "Hop"), ("{title:Truncate( 3)}", nil),
            ("{file:replace(_, -)}", "Rip-One"), ("{file:replace( _ , - )}", "Rip-One"),
            ("{file:replace(\"_\", \" \")}", "Rip One"),
            ("{file:replace(_,)}", "RipOne"), ("{file:replace(O, )}", "Rip_ne"),
            ("{artist:replace(\"The \", \"\"):first(1)}", "A"),
            ("{artist:first(1):replace(\"The \", \"\")}", "T"),
            ("{artist:replace(/, \" \")}", "The AC DC"),
            ("{title:replace(\", \", \",\")}", "Hope,Up and Down"),
            ("{title:replace(\"p\", \"\\\"\")}", "Ho_e, U_ and Down"),
            ("{title:first(4):uppercase - }x", "HOPE - x"),
            ("{title:lowercase:titlecase:replace(U, u)}", "Hope, up And Down"),
            // Nothing is left of the first, so the next one counts
            ("{artist:replace(\"The AC/DC\", \"\") - |file}", "Rip_One"),
            ("{title:first(5):last(1):replace(\",\", \" \")|\"none\"}", "none"),
        ] as [(String, String?)])
    func filters(pattern: String, path: String?) throws {
        let parsed = PathPattern.parse(pattern, for: .music)
        guard let path else {
            #expect(throws: PathPatternError.self) { try parsed.get() }
            return
        }
        #expect(try parsed.get().path(for: Self.file) == .success(path + ".mp3"))
    }

    @Test("A file whose text has nothing left is skipped, as one without the tag")
    func nothingLeft() throws {
        let pattern = try PathPattern.parse("{file:replace(Rip_One, )}", for: .music).get()
        #expect(pattern.path(for: Self.file) == .failure(MissingTags(tags: ["file"])))
    }

    @Test(
        "A wrong filter says what is wrong and where",
        arguments: [
            ("{title:first}", .invalidFilterNumber(.first), 13),
            ("{title:last(0)}", .invalidFilterNumber(.last), 12),
            ("{title:truncate(256)}", .invalidFilterNumber(.truncate), 16),
            ("{title:first(-1)}", .invalidFilterNumber(.first), 13),
            ("{track:first(1)}", .unsupportedFilter(.first, .track), 8),
            ("{year:replace(1, 2)}", .unsupportedFilter(.replace, .year), 7),
            ("{title:replace}", .invalidFilterTexts(.replace), 15),
            ("{title:replace()}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(a)}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(, a)}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(\"\", a)}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(a, b, c)}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(\"a\" b, c)}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(a\"b, c)}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(a, b", .invalidFilterTexts(.replace), 15),
            ("{title:replace(a, b}", .invalidFilterTexts(.replace), 15),
            ("{title:replace(a, \"b)}", .unclosedQuote, 19),
            ("{title:replace(a, b/c)}", .slashInBraces, 20),
            ("{title:replace(a, \"/\")}", .slashInBraces, 20),
            ("{title:replace(\\a, b)}", .unknownEscape("a"), 16),
        ] as [(String, PathPatternError.Problem, Int)])
    func errors(pattern: String, problem: PathPatternError.Problem, position: Int) {
        #expect(
            PathPattern.parse(pattern, for: .music)
                == .failure(PathPatternError(problem: problem, position: position)))
    }

    @Test("In a .files, a # in a filter needs a \\, as everywhere")
    func inSettings() async throws {
        for (escape, isRight) in [("\\", true), ("", false)] {
            let text = "musicPath = {title:replace(\"\(escape)#\", \"No\")} # numbers"
            try await Sides.with(left: [".files": Data(text.utf8)]) { sides in
                let config = await Config.read(from: joinPath(sides.leftPath, ".files"))
                let patterns = PathPatterns.parse(try #require(config).patterns)
                #expect(((try? patterns.get()) != nil) == isRight)
            }
        }
    }
}

@Suite("Properties of filters for texts", .hegel)
struct TextFilterProperties {
    private static let part = Gen.string(of: .characters("ab ,)(\"/\\{}|:é_"), count: 0...3)

    private static let filter = Gen<TextFilter> { tc in
        switch try tc.draw(.int(in: 0...4)) {
            case 0: .first(try tc.draw(.int(in: 1...8)))
            case 1: .last(try tc.draw(.int(in: 1...8)))
            case 2: .truncate(try tc.draw(.int(in: 1...12)))
            case 3: .letters(try tc.draw(.element(of: [.title, .lower, .upper])))
            default:
                .replace(
                    try tc.draw(.string(of: .characters("ab ,)(\"/\\{}|:é_"), count: 1...2)),
                    try tc.draw(part).filter { $0 != "/" })
        }
    }

    /// The filter as a user writes it. Without quotes only where that is the same text.
    private static func written(_ filter: TextFilter, quotes: Bool) -> String {
        func text(_ text: String) -> String {
            let escaped = text.map { "\"\\{}".contains($0) ? "\\\($0)" : "\($0)" }.joined()
            let isPlain = text.trimmingSpaces() == text && !text.contains { ",)".contains($0) }
            return isPlain && !quotes ? escaped : "\"\(escaped)\""
        }
        return switch filter {
            case .first(let count): "first(\(count))"
            case .last(let count): "last(\(count))"
            case .truncate(let count): "truncate(\(count))"
            case .letters(.title): "titlecase"
            case .letters(.lower): "lowercase"
            case .letters(.upper): "uppercase"
            case .replace(let old, let new): "replace(\(text(old)), \(text(new)))"
        }
    }

    /// What a filter does, said in another way
    private static func model(_ filter: TextFilter, _ text: String) -> String {
        let letters = Array(text)
        switch filter {
            case .first(let count): return String(letters[..<min(count, letters.count)])
            case .last(let count): return String(letters[max(0, letters.count - count)...])
            case .letters(.lower): return letters.map { $0.lowercased() }.joined()
            case .letters(.upper): return letters.map { $0.uppercased() }.joined()
            case .letters(.title):
                let isAllCapitals = !letters.contains(where: \.isLowercase)
                return letters.indices.map { index in
                    let startsWord = index == 0 || !letters[index - 1].isLetter
                    return startsWord
                        ? letters[index].uppercased()
                        : isAllCapitals ? letters[index].lowercased() : String(letters[index])
                }
                .joined()
            case .replace(let old, let new):
                return text.components(separatedBy: old).joined(separator: new)
            case .truncate(let count):
                guard letters.count > count else {
                    return text
                }
                // The longest start that ends with a word, or else as many letters as fit
                let ends = (1...count).filter { letters[$0] == " " && letters[$0 - 1] != " " }
                return String(letters[..<(ends.last ?? count)])
        }
    }

    /// Filters read back as they were written, and each does what the model says to the result
    /// of the one before. A text with nothing left is no value.
    @Test(.hegel(testCases: 2_000))
    func filtersFollowTheModel() throws {
        try property(reaching: [
            "nothing left", "cut at a word", "cut in a word", "replaced", "several",
        ]) { tc in
            let title = try tc.draw(
                .string(of: .characters("abAB  ,)(\"/\\{}|:é_"), count: 1...14), named: "title")
            let filters = try tc.draw(.array(of: Self.filter, count: 1...4), named: "filters")
            let quotes = try tc.draw(.bool(), named: "quotes")
            let suffix = try tc.draw(.element(of: ["", " - ", ")"]), named: "suffix")

            let written = filters.map { ":" + Self.written($0, quotes: quotes) }.joined()
            let pattern = try PathPattern.parse("{title\(written)\(suffix)}", for: .music).get()
            let tag = FilteredTag(tag: .title, texts: filters, suffix: suffix)
            #expect(pattern.names == [[.tags([tag], fallback: nil)]], "\(written)")

            var text = title
            for filter in filters {
                let changed = Self.model(filter, text)
                if case .truncate(let count) = filter, text.count > count {
                    try tc.event(changed.count < count ? "cut at a word" : "cut in a word")
                }
                if case .replace = filter, changed != text { try tc.event("replaced") }
                text = changed
            }
            let isEmpty = text.trimmingSpaces().isEmpty
            let file = MediaFile(
                name: "x.mp3", modificationDate: nil, tags: .music(MusicTags(title: title)))
            #expect(tag.text(in: file) == (isEmpty ? nil : text + suffix), "\(written)")
            if isEmpty { try tc.event("nothing left") }
            if filters.count > 1 { try tc.event("several") }
        }
    }
}
