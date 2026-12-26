extension Array {
    /// The elements in groups, each up to and with one for which `isEnd` is true. The last
    /// group can have no such end.
    func split(after isEnd: (Element) -> Bool) -> [ArraySlice<Element>] {
        let ends = indices.filter { isEnd(self[$0]) }.map { $0 + 1 }
        let bounds = ends.last == count ? ends : ends + [count]
        return zip([0] + bounds, bounds).map { self[$0..<$1] }.filter { !$0.isEmpty }
    }
}
