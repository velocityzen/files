extension String {
    /// The one of these names that this most likely is a misspelling of, or nil if none is near.
    /// Upper and lower case count as the same.
    func misspelled(oneOf names: [String]) -> String? {
        // In a short name, two edits lead to another word: `date` is not `make`
        let limit = count < 6 ? 1 : 2
        return names.map { (name: $0, edits: edits(to: $0)) }
            .min { $0.edits < $1.edits }
            .flatMap { $0.edits <= limit ? $0.name : nil }
    }

    /// How many characters are added, left out or changed. Two in the wrong order count as one,
    /// because that is how `titel` happens.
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
