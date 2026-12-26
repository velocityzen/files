/// A tag in a pattern, and what the filters after it say: `{disc:gt(1)-}`
struct FilteredTag: Sendable, Equatable {
    let tag: PathTag
    /// From `pad`: the fewest digits of the number. If it is nil, the biggest number says
    /// how many.
    var digits: Int? = nil
    /// From `gt`: the tag has a value only if there are more than this many tracks or discs
    var moreThan: Int? = nil
    /// From `lt`: only if there are fewer
    var lessThan: Int? = nil
    /// From `eq`: only if there are exactly this many
    var exactly: Int? = nil
    /// What changes the text, in the order in which it happens
    var texts: [TextFilter] = []
    /// The text after the filters, which is there only if the tag has a value
    var suffix = ""

    /// Whether a file can have the tag and still no value for the pattern
    var hasCondition: Bool {
        moreThan != nil || lessThan != nil || exactly != nil
    }

    /// Whether the text depends on other files too
    var needsBiggest: Bool {
        [.track, .disc, .season, .episode].contains(tag) && (digits == nil || hasCondition)
    }

    /// What the pattern puts in the tag's place, or nil if the file has no value for it
    func text(in file: MediaFile) -> String? {
        switch file.value(tag) {
            case .text(let text): changed(text).map { $0 + suffix }
            case .number(let number):
                isMet(by: number.biggest) ? number.text(digits: digits) + suffix : nil
            case nil: nil
        }
    }

    /// The text after all changes, or nil if they leave nothing to see: the file then has no
    /// more for a name than one without the tag
    private func changed(_ text: String) -> String? {
        guard !texts.isEmpty else {
            return text
        }
        let changed = texts.reduce(text) { $1.applied(to: $0) }
        return changed.allSatisfy(\.isWhitespace) ? nil : changed
    }

    /// Whether every condition is true for the number of tracks or discs
    private func isMet(by biggest: Int) -> Bool {
        (moreThan.map { biggest > $0 } ?? true) && (lessThan.map { biggest < $0 } ?? true)
            && (exactly.map { biggest == $0 } ?? true)
    }
}

/// What a pattern can do with a value, by its name in the pattern
public enum TagFilter: String, CaseIterable, Sendable {
    /// `{track:pad(3)}` writes a number with three digits or more
    case pad
    /// `{disc:gt(1)}` has a value only if the album has more than one disc
    case gt
    /// `{track:lt(100)}` has a value only if the album has fewer than 100 tracks
    case lt
    /// `{disc:eq(1)}` has a value only if the album has exactly one disc
    case eq
    /// `{title:titlecase}` starts each word with a capital letter
    case titlecase
    case lowercase
    case uppercase
    /// `{artist:first(1)}` is the first letter
    case first
    case last
    /// `{title:truncate(40)}` has at most 40 characters, and ends with a whole word
    case truncate
    /// `{title:replace("_", " ")}` puts the second text in each place of the first
    case replace

    /// The numbers that can be in its parentheses, or nil if it takes no number
    var numbers: ClosedRange<Int>? {
        switch self {
            case .pad: 1...9
            case .gt: 0...999
            case .lt, .eq: 1...999
            // A file name has 255 bytes at most
            case .first, .last, .truncate: 1...255
            case .titlecase, .lowercase, .uppercase, .replace: nil
        }
    }

    /// The tags that it can follow
    var tags: [PathTag] {
        switch self {
            case .pad: PathTag.allCases.filter(\.isNumber)
            case .gt, .lt, .eq: [.track, .disc]
            case .titlecase, .lowercase, .uppercase, .first, .last, .truncate, .replace:
                PathTag.allCases.filter { !$0.isNumber }
        }
    }
}

extension PathTag {
    fileprivate var isNumber: Bool {
        switch self {
            case .file, .title, .artist, .album, .albumArtist, .genre, .composer, .show, .make,
                .camera, .lens:
                false
            case .modifiedYear, .modifiedMonth, .modifiedDay, .track, .disc, .season, .episode,
                .year, .month, .day, .hour, .minute, .second:
                true
        }
    }
}
