extension Substring {
    /// Returns the text without white space and byte order marks at both ends.
    ///
    /// This compares Unicode scalars, not characters. In Swift, a space can combine with an accent
    /// after it, or with some letters before it, to one `Character`. It is still a space.
    ///
    /// The method `trimmingCharacters(in:)` of Foundation gives almost the same result, but it is
    /// slower. The parser trims each line and each value, so the difference matters.
    func trimmingWhitespace() -> Substring {
        let scalars = unicodeScalars
        guard let first = scalars.firstIndex(where: { !$0.isBlank }),
            let last = scalars.lastIndex(where: { !$0.isBlank })
        else {
            return Substring(scalars[scalars.endIndex...])
        }
        return Substring(scalars[first...last])
    }
}

extension Unicode.Scalar {
    /// A Boolean value that indicates whether this is white space or a byte order mark.
    var isBlank: Bool {
        properties.isWhitespace || self == "\u{FEFF}"
    }

    /// A Boolean value that indicates whether this is one of the digits from 0 to 9.
    ///
    /// Digits of other scripts and superscript digits do not count.
    var isASCIIDigit: Bool {
        ("0"..."9").contains(self)
    }
}
