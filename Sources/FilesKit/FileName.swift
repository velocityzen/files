/// Makes file names from text that can contain any character, such as the title of a song.
enum FileName {
    /// The maximum length of a file name in most file systems, in bytes.
    static let maxBytes = 255
    /// The maximum length of a name without its extension.
    ///
    /// The rest of ``maxBytes`` is for the extension and for a number such as ` (2)`.
    private static let maxStemBytes = 240
    private static let reserved: Set<Unicode.Scalar> = [
        "/", "\\", ":", "*", "?", "\"", "<", ">", "|",
    ]

    /// Makes a text safe to use as a file name.
    ///
    /// This replaces each character that is not valid in a file name with `_`. It also removes
    /// white space at both ends and dots at the end, because Finder and Windows remove them too.
    ///
    /// An invisible joiner between two visible characters stays, because it is a part of the text.
    /// For example, the emoji of a family is several emoji with joiners, and some Persian words
    /// need one. Any other joiner becomes `_`.
    ///
    /// The search at both ends compares Unicode scalars, not characters, because a space or a dot
    /// can combine with a letter before it to one `Character`.
    ///
    /// - Parameters:
    ///   - name: The text.
    ///   - maxBytes: The maximum length of the result in UTF-8.
    /// - Returns: The file name, or `_` if nothing of the text is left.
    static func sanitized(_ name: String, maxBytes: Int = maxStemBytes) -> String {
        let safe = prefix(
            String(replacingLooseJoiners(in: name).lazy.map(safeCharacter)), maxBytes: maxBytes
        ).unicodeScalars
        guard let first = safe.firstIndex(where: { !$0.isBlank }),
            // A cut can leave a joiner at the end
            let last = safe.lastIndex(where: { $0 != "." && !$0.isBlank && !isJoiner($0) })
        else {
            return "_"
        }
        return String(safe[first...last])
    }

    /// Returns the character, or `_` if a file name cannot contain it.
    ///
    /// This looks at each Unicode scalar of the character. For example, a slash with an accent is
    /// one `Character`, but the slash still splits a path.
    private static func safeCharacter(_ character: Character) -> Character {
        let isUnsafe = character.unicodeScalars.contains { scalar in
            reserved.contains(scalar) || isControl(scalar) && !isJoiner(scalar)
        }
        return isUnsafe ? "_" : character
    }

    /// Replaces each joiner that is not between two visible characters with `_`.
    private static func replacingLooseJoiners(in name: String) -> String {
        guard name.unicodeScalars.contains(where: isJoiner) else {
            return name
        }
        let scalars = Array(name.unicodeScalars)
        let isVisible = { (index: Int) in
            scalars.indices.contains(index) && Self.isVisible(scalars[index])
        }
        let replaced = scalars.indices.map { index in
            !isJoiner(scalars[index]) || isVisible(index - 1) && isVisible(index + 1)
                ? scalars[index] : "_"
        }
        return String(String.UnicodeScalarView(replaced))
    }

    /// Returns `true` for a scalar that stays in a file name and that a reader can see.
    ///
    /// A dot does not count, because dots at the end of a name are removed.
    private static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        scalar != "." && !scalar.isBlank && !reserved.contains(scalar) && !isControl(scalar)
    }

    /// Returns `true` for U+200C and U+200D, which say how two characters join.
    static func isJoiner(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "\u{200C}" || scalar == "\u{200D}"
    }

    /// Returns `true` for a control character or an invisible format character.
    ///
    /// The result is the same as with `CharacterSet.controlCharacters`. That property is slow,
    /// because it makes a new set each time.
    static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
            case .control, .format: true
            default: false
        }
    }

    /// Returns as many whole characters from the start as fit in a number of bytes.
    private static func prefix(_ text: String, maxBytes: Int) -> String {
        guard text.utf8.count > maxBytes else {
            return text
        }
        var bytes = 0
        return String(
            text.prefix { character in
                bytes += character.utf8.count
                return bytes <= maxBytes
            })
    }
}
