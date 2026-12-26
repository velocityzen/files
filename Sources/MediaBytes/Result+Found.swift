extension Result {
    /// The next step for something that was found. If nothing was found, the step is left out
    /// and nothing is the answer.
    package func flatMapFound<Found, Next>(
        _ next: (Found) -> Result<Next?, Failure>
    ) -> Result<Next?, Failure> where Success == Found? {
        flatMap { found in found.map(next) ?? .success(nil) }
    }

    /// The same for a step that always gives a value
    package func mapFound<Found, Next>(
        _ next: (Found) -> Result<Next, Failure>
    ) -> Result<Next?, Failure> where Success == Found? {
        flatMapFound { next($0).map(Optional.some) }
    }
}
