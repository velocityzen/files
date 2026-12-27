extension String {
    /// Returns the name that the user probably wanted to write.
    ///
    /// The letter case does not matter.
    ///
    /// - Parameter names: The valid names.
    /// - Returns: The most similar name, or `nil` if no name is similar enough.
    func misspelled(oneOf names: [String]) -> String? {
        // Two edits can change a short word to a different word, such as `date` to `make`
        let limit = count < 6 ? 1 : 2
        return names.map { (name: $0, edits: edits(to: $0)) }
            .min { $0.edits < $1.edits }
            .flatMap { $0.edits <= limit ? $0.name : nil }
    }

    /// Returns the number of characters that are added, missing or different.
    ///
    /// Two characters in the wrong order count as one edit, because this is a frequent mistake. An
    /// example is `titel` for `title`.
    private func edits(to name: String) -> Int {
        let (written, meant) = (Array(lowercased()), Array(name.lowercased()))
        let isSwapped = written.indices.dropLast().contains { index in
            var swapped = written
            swapped.swapAt(index, index + 1)
            return swapped == meant
        }
        return isSwapped
            ? min(1, levenshteinDistance(written, meant)) : levenshteinDistance(written, meant)
    }
}
