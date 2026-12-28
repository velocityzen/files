import FP

extension MusicTags {
    /// Creates tags from the texts of a file.
    ///
    /// If a file has several texts with the same name, only the first one counts.
    ///
    /// - Parameters:
    ///   - texts: The texts in file order.
    ///   - names: The names that the tag system of the file uses.
    init(_ texts: [TagText], _ names: TagNames) {
        self.init(
            title: texts.first(names.title),
            artist: texts.first(names.artist),
            album: texts.first(names.album),
            albumArtist: texts.first(names.albumArtist),
            track: texts.first(names.track, Self.number),
            trackTotal: texts.first(names.track, Self.total)
                ?? texts.first(names.trackTotal, Self.number),
            disc: texts.first(names.disc, Self.number),
            discTotal: texts.first(names.disc, Self.total)
                ?? texts.first(names.discTotal, Self.number),
            year: texts.first(names.date, Self.year),
            genre: texts.first(names.genre),
            composer: texts.first(names.composer)
        )
    }

    /// Returns the number at the start of a text, such as 3 for `3/12` and `03`.
    ///
    /// The result is `nil` for zero, because programs write a zero if they do not know the number.
    private static func number(_ text: String) -> Int? {
        Int(text.prefix(while: \.isASCIIDigit)).flatMap(Self.positive)
    }

    /// Returns the number after the slash, such as 12 for `3/12`.
    private static func total(_ text: String) -> Int? {
        text.firstIndex(of: "/").flatMap { slash in
            number(String(text[slash...].dropFirst().drop { $0 == " " }))
        }
    }

    /// Returns the year in a date.
    ///
    /// The year is the first four digits in a row, such as 2005 for `2005-08-08`, `20050808` and
    /// `08/08/2005`.
    private static func year(_ text: String) -> Int? {
        text.split { !$0.isASCIIDigit }
            .first { $0.count >= 4 }
            .flatMap { Int($0.prefix(4)) }
            .flatMap(Self.positive)
    }

    /// Returns the number, or `nil` if it is not positive.
    private static func positive(_ number: Int) -> Int? {
        number > 0 ? number : nil
    }
}

extension [TagText] {
    /// Returns the value of the first name whose text has one.
    ///
    /// This searches the whole array for each name. A file has only a few texts, so this is faster
    /// than a dictionary.
    ///
    /// - Parameters:
    ///   - names: The names to look for. The preferred name comes first.
    ///   - value: Converts a text to a value, or returns `nil` if the text has none.
    fileprivate func first<Value>(_ names: [String], _ value: (String) -> Value?) -> Value? {
        for name in names {
            if let found = first(where: { $0.name == name }).flatMap({ value($0.text) }) {
                return found
            }
        }
        return nil
    }

    /// Returns the text of the first name that has one.
    fileprivate func first(_ names: [String]) -> String? {
        first(names) { $0 }
    }
}

extension Character {
    /// A Boolean value that indicates whether this is one of the digits from 0 to 9.
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

extension Result where Success == MusicTags {
    /// Returns the tags from another place in the file if this result has no tags.
    ///
    /// - Parameter other: Reads the tags from the other place. It runs only if necessary.
    func orIfEmpty(_ other: () -> Self) -> Self {
        switch self {
            case .success(let tags) where tags == MusicTags(): other()
            default: self
        }
    }
}
