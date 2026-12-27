extension Sequence {
    /// Returns the first value that `read` finds in the elements of the sequence.
    ///
    /// The search stops at the first value or the first failure. It does not read the elements
    /// after that.
    ///
    /// - Parameter read: Reads one element, and returns `nil` if the element has no value.
    /// - Returns: The first value, or `nil` if no element has one.
    @inlinable
    package func firstValue<Value, Failure: Error>(
        _ read: (Element) -> Result<Value?, Failure>
    ) -> Result<Value?, Failure> {
        for element in self {
            switch read(element) {
                case .success(nil): continue
                case let result: return result
            }
        }
        return .success(nil)
    }
}
