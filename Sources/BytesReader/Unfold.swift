/// Collects values that follow one another, where each value says where the next one is.
///
/// This always ends for a file, because each read has a cost and the total cost has a limit. See
/// ``ByteReader``.
///
/// - Parameters:
///   - start: The state of the first step, such as an offset in a file.
///   - isLast: Returns `true` for the last value to collect.
///   - next: Reads the value at a state and returns it with the next state. It returns `nil` if
///     there are no more values.
/// - Returns: The values in order, or the first failure.
@inlinable
package func unfold<State, Value, Failure: Error>(
    from start: State, until isLast: (Value) -> Bool = { _ in false },
    _ next: (State) -> Result<(value: Value, next: State)?, Failure>
) -> Result<[Value], Failure> {
    var values: [Value] = []
    var state = start
    while true {
        switch next(state) {
            case .failure(let error): return .failure(error)
            case .success(nil): return .success(values)
            case .success(let (value, following)?):
                if values.isEmpty {
                    // Most lists have a few values, and this saves the first steps of growth
                    values.reserveCapacity(8)
                }
                values.append(value)
                guard !isLast(value) else {
                    return .success(values)
                }
                state = following
        }
    }
}
