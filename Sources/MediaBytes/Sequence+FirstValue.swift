extension Sequence {
    /// The first value that `read` finds, or nil if it finds none. The elements after it are
    /// not read, and a failure before it is the answer.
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
