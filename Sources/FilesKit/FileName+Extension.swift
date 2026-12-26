extension FileName {
    /// A name in two parts, at its last dot: `a.b.mp3` is `a.b` and `mp3`. A name has no
    /// extension if it is hidden and has no other dot, if it ends in a dot, or if a space or a
    /// control character follows the last dot.
    ///
    /// The dot is found a scalar at a time, since a dot after U+0D4E is part of one `Character`
    /// with it. `NSString.pathExtension` finds it on macOS, and misses it on Linux. The parts are
    /// slices of the name, because a scan splits the name of every file.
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
