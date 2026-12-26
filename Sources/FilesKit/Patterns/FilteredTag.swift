/// A tag in a pattern, and what the filters after it say: `{disc:gt(1)-}`
struct FilteredTag: Sendable, Equatable {
    let tag: PathTag
    /// From `pad`: the fewest digits of the number. If it is nil, the biggest number says
    /// how many.
    var digits: Int? = nil
    /// From `gt`: the tag has a value only if there are more than this many tracks or discs
    var moreThan: Int? = nil
    /// The text after the filters, which is there only if the tag has a value
    var suffix = ""

    /// Whether the text depends on other files too
    var needsBiggest: Bool {
        [.track, .disc, .season, .episode].contains(tag) && (digits == nil || moreThan != nil)
    }

    /// What the pattern puts in the tag's place, or nil if the file has no value for it
    func text(in file: MediaFile) -> String? {
        switch file.value(tag) {
            case .text(let text): text + suffix
            case .number(let number):
                moreThan.map { number.biggest > $0 } ?? true
                    ? number.text(digits: digits) + suffix : nil
            case nil: nil
        }
    }
}

/// What a pattern can do with a number, by its name in the pattern
public enum TagFilter: String, CaseIterable, Sendable {
    /// `{track:pad(3)}` writes a number with three digits or more
    case pad
    /// `{disc:gt(1)}` has a value only if the album has more than one disc
    case gt

    /// The numbers that can be in its parentheses
    var numbers: ClosedRange<Int> {
        switch self {
            case .pad: 1...9
            case .gt: 0...999
        }
    }

    /// The tags that it can follow
    var tags: [PathTag] {
        switch self {
            case .pad: PathTag.allCases.filter(\.isNumber)
            case .gt: [.track, .disc]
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
