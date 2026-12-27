extension Array {
    /// Splits the array into groups after each element that ends a group.
    ///
    /// The end is part of its group. The last group can be without an end.
    ///
    /// - Parameter isEnd: Returns `true` for an element that ends a group.
    func split(after isEnd: (Element) -> Bool) -> [ArraySlice<Element>] {
        let ends = indices.filter { isEnd(self[$0]) }.map { $0 + 1 }
        let bounds = ends.last == count ? ends : ends + [count]
        return zip([0] + bounds, bounds).map { self[$0..<$1] }.filter { !$0.isEmpty }
    }
}
