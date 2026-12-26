/// Capital and small letters in the text of a tag
enum LetterCase: Sendable, Equatable {
    case title
    case lower
    case upper

    /// The same for every user, whatever the language of the computer is, so two computers give
    /// a file one name
    func applied(to text: String) -> String {
        switch self {
            case .title: Self.titlecased(text)
            case .lower: text.lowercased()
            case .upper: text.uppercased()
        }
    }

    /// Each word with a capital at its start. The other letters stay as they are, so `DJ` and
    /// `McCartney` keep their capitals. In a text that is all in capitals they say nothing, and
    /// it gets small letters first.
    private static func titlecased(_ text: String) -> String {
        let isAllCapitals = text == text.uppercased() && text != text.lowercased()
        var isInWord = false
        return (isAllCapitals ? text.lowercased() : text).reduce(into: "") { result, character in
            result += isInWord ? String(character) : capital(character)
            // `don't` is one word, and `'til` starts after its apostrophe
            if character != "'", character != "\u{2019}" {
                isInWord = character.isLetter || character.isNumber
            }
        }
    }

    /// The form of a letter at the start of a word, which is not always the capital: `ǆ` is `ǅ`
    private static func capital(_ character: Character) -> String {
        let scalars = character.unicodeScalars
        return (scalars.first?.properties.titlecaseMapping ?? "")
            + String(String.UnicodeScalarView(scalars.dropFirst()))
    }
}
