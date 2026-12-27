extension FileName {
    /// Splits a file name at its last dot. For example, `a.b.mp3` becomes `a.b` and `mp3`.
    ///
    /// The extension is `nil` in these cases:
    ///
    /// - The name has no dot, or only dots at its start, such as `.gitignore`.
    /// - The name ends with a dot.
    /// - The text after the last dot contains white space or a control character.
    ///
    /// This compares Unicode scalars, not characters, because a dot can combine with a letter
    /// before it to one `Character`. The `pathExtension` of `NSString` finds such a dot on macOS,
    /// but not on Linux.
    ///
    /// The parts are slices, which need no copy. A scan splits the name of each file.
    static func split(_ name: String) -> (stem: Substring, pathExtension: Substring?) {
        let scalars = name.unicodeScalars
        guard let dot = scalars.lastIndex(of: "."),
            scalars[..<dot].contains(where: { $0 != "." })
        else {
            return (name[...], nil)
        }
        let pathExtension = scalars[scalars.index(after: dot)...]
        guard !pathExtension.isEmpty,
            !pathExtension.contains(where: { $0.isBlank || isControl($0) })
        else {
            return (name[...], nil)
        }
        return (Substring(scalars[..<dot]), Substring(pathExtension))
    }
}
