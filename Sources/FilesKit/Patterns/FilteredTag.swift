/// A tag in a pattern together with its filters, such as `{disc:gt(1)-}`.
struct FilteredTag: Sendable, Equatable {
    let tag: PathTag
    /// The minimum number of digits, from the filter `pad`. If it is `nil`, the largest number of
    /// the album or show decides.
    var digits: Int? = nil
    /// The number from the filter `gt`. The tag has a value only if the album has more tracks or
    /// discs than this.
    var moreThan: Int? = nil
    /// The number from the filter `lt`. The tag has a value only if the album has fewer tracks or
    /// discs than this.
    var lessThan: Int? = nil
    /// The number from the filter `eq`. The tag has a value only if the album has exactly this
    /// many tracks or discs.
    var exactly: Int? = nil
    /// The filters that change the text, in the order in which they apply.
    var texts: [TextFilter] = []
    /// The text after the filters. A path contains it only if the tag has a value.
    var suffix = ""

    /// A Boolean value that indicates whether the tag has a condition.
    ///
    /// If the condition is false, the tag has no value, although the file has one.
    var hasCondition: Bool {
        moreThan != nil || lessThan != nil || exactly != nil
    }

    /// A Boolean value that indicates whether the text also depends on other files.
    var needsBiggest: Bool {
        [.track, .disc, .season, .episode].contains(tag) && (digits == nil || hasCondition)
    }

    /// Returns the text that replaces the tag in a path, or `nil` if the file has no value for it.
    func text(in file: MediaFile) -> String? {
        switch file.value(tag) {
            case .text(let text): changed(text).map { $0 + suffix }
            case .number(let number):
                isMet(by: number.biggest) ? number.text(digits: digits) + suffix : nil
            case nil: nil
        }
    }

    /// Applies all text filters.
    ///
    /// The result is `nil` if only white space is left. The file then counts as a file without the
    /// tag, because white space cannot name a file.
    private func changed(_ text: String) -> String? {
        guard !texts.isEmpty else {
            return text
        }
        let changed = texts.reduce(text) { $1.applied(to: $0) }
        return changed.allSatisfy(\.isWhitespace) ? nil : changed
    }

    /// Returns `true` if the number of tracks or discs meets all conditions.
    private func isMet(by biggest: Int) -> Bool {
        (moreThan.map { biggest > $0 } ?? true) && (lessThan.map { biggest < $0 } ?? true)
            && (exactly.map { biggest == $0 } ?? true)
    }
}

/// A filter that changes or tests the value of a tag in a ``PathPattern``.
///
/// A filter comes after the name of a tag and a colon, such as `{track:pad(3)}`. The raw value is
/// the name of the filter in a pattern. A tag can have several filters.
public enum TagFilter: String, CaseIterable, Sendable {
    /// Writes a number with at least this many digits.
    ///
    /// For example, `{track:pad(3)}` gives `007` for track 7.
    case pad
    /// Gives a value only if the album has more tracks or discs than the number.
    ///
    /// For example, `{disc:gt(1)}` has a value only if the album has more than one disc.
    case greaterThan = "gt"
    /// Gives a value only if the album has fewer tracks or discs than the number.
    ///
    /// For example, `{track:lt(100)}` has a value only if the album has fewer than 100 tracks.
    case lessThan = "lt"
    /// Gives a value only if the number of tracks or discs is equal to the number.
    ///
    /// For example, `{disc:eq(1)}` has a value only if the album has exactly one disc.
    case equalTo = "eq"
    /// Starts each word with an uppercase letter, as in `{title:titlecase}`.
    ///
    /// The other letters stay as they are, so names such as `McCartney` are correct. If the whole
    /// text is uppercase, the other letters become lowercase.
    case titlecase
    /// Changes all letters to lowercase, as in `{title:lowercase}`.
    case lowercase
    /// Changes all letters to uppercase, as in `{title:uppercase}`.
    case uppercase
    /// Keeps the first characters of a text.
    ///
    /// For example, `{artist:first(1)}` gives the first letter of the artist.
    case first
    /// Keeps the last characters of a text.
    ///
    /// For example, `{file:last(4)}` gives the last four characters of the file name.
    case last
    /// Shortens a text to at most this many characters, and ends it with a whole word.
    ///
    /// For example, `{title:truncate(40)}` gives as many words as fit in 40 characters.
    case truncate
    /// Replaces each occurrence of a text with another text.
    ///
    /// For example, `{title:replace("_", " ")}` changes underscores to spaces.
    case replace

    /// The numbers that the filter accepts in parentheses, or `nil` if it takes no number.
    var numbers: ClosedRange<Int>? {
        switch self {
            case .pad: 1...9
            case .greaterThan: 0...999
            case .lessThan, .equalTo: 1...999
            // A file name has at most 255 bytes
            case .first, .last, .truncate: 1...255
            case .titlecase, .lowercase, .uppercase, .replace: nil
        }
    }

    /// The tags that can have this filter.
    var tags: [PathTag] {
        switch self {
            case .pad: PathTag.allCases.filter(\.isNumber)
            case .greaterThan, .lessThan, .equalTo: [.track, .disc]
            case .titlecase, .lowercase, .uppercase, .first, .last, .truncate, .replace:
                PathTag.allCases.filter { !$0.isNumber }
        }
    }
}

extension PathTag {
    /// A Boolean value that indicates whether the value of the tag is a number.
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
