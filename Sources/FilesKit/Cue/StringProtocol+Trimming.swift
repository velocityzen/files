extension Substring {
    /// The text without leading and trailing whitespace or byte order marks.
    ///
    /// Found a scalar at a time: a space followed by a combining accent is one `Character`,
    /// and one that a U+0D4E before it joins is too, but the space is still whitespace. Native,
    /// unlike `trimmingCharacters(in:)`, which bridges to `NSString` and is called with a
    /// character set that is built again each time; a cue sheet trims every line and value, so
    /// that cost adds up.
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
    /// Whitespace or a byte order mark
    var isBlank: Bool {
        properties.isWhitespace || self == "\u{FEFF}"
    }

    /// A digit from 0 to 9, not one of another script or a superscript
    var isASCIIDigit: Bool {
        ("0"..."9").contains(self)
    }
}
