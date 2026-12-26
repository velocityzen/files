/// Reads values that follow one another in a file, where only reading one tells where the next
/// one is. Ends after the first value for which `isLast` is true, or where `next` gives nil.
/// Every read costs something (see `ByteReader`), so a file can't make this go on forever.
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
                values.append(value)
                guard !isLast(value) else {
                    return .success(values)
                }
                state = following
        }
    }
}
