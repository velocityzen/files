/// The letter case of a text.
enum LetterCase: Sendable, Equatable {
    /// Each word starts with an uppercase letter.
    case title
    case lower
    case upper

    /// Returns a text in this letter case.
    ///
    /// The result does not depend on the language of the computer. A file therefore gets the same
    /// name on each computer.
    func applied(to text: String) -> String {
        switch self {
            case .title: Self.titlecased(text)
            case .lower: text.lowercased()
            case .upper: text.uppercased()
        }
    }

    /// Returns a text in which each word starts with an uppercase letter.
    ///
    /// The other letters stay as they are, so `DJ` and `McCartney` do not change. If the whole text
    /// is uppercase, it is changed to lowercase first.
    private static func titlecased(_ text: String) -> String {
        let isAllCapitals = text == text.uppercased() && text != text.lowercased()
        var isInWord = false
        return (isAllCapitals ? text.lowercased() : text).reduce(into: "") { result, character in
            result += isInWord ? String(character) : capital(character)
            // An apostrophe does not end a word, as in `don't`, and does not start one, as in
            // `'til`
            if character != "'", character != "\u{2019}" {
                isInWord = character.isLetter || character.isNumber
            }
        }
    }

    /// Returns the form of a letter at the start of a word.
    ///
    /// This is not always the uppercase letter. For example, `ǆ` becomes `ǅ`.
    private static func capital(_ character: Character) -> String {
        let scalars = character.unicodeScalars
        return (scalars.first?.properties.titlecaseMapping ?? "")
            + String(String.UnicodeScalarView(scalars.dropFirst()))
    }
}
