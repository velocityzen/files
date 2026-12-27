extension Result {
    /// Runs the next step on an optional value, if there is one.
    ///
    /// Use this after a search that can find nothing. If the value is `nil`, the step does not run
    /// and the result is a success with `nil`.
    ///
    /// - Parameter next: A step that can also find nothing.
    @inlinable
    package func flatMapFound<Found, Next>(
        _ next: (Found) -> Result<Next?, Failure>
    ) -> Result<Next?, Failure> where Success == Found? {
        flatMap { found in found.map(next) ?? .success(nil) }
    }

    /// Runs the next step on an optional value, if there is one.
    ///
    /// This is the same as ``flatMapFound(_:)``, for a step that always gives a value.
    ///
    /// - Parameter next: A step that gives a value or fails.
    @inlinable
    package func mapFound<Found, Next>(
        _ next: (Found) -> Result<Next, Failure>
    ) -> Result<Next?, Failure> where Success == Found? {
        flatMapFound { next($0).map(Optional.some) }
    }
}
