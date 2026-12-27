import Testing

@testable import BytesReader

/// The helpers that go through a file step by step
@Suite("Steps")
struct StepsTests {
    private typealias Step = Result<(value: Int, next: Int)?, MediaTagsError>

    @Test("Values are read until there is no next one")
    func unfolding() {
        let values = unfold(from: 1) { state -> Step in
            .success(state > 4 ? nil : (state * 10, state + 1))
        }
        #expect(values == .success([10, 20, 30, 40]))
    }

    @Test("Nothing after the last value is read, and it is part of the answer")
    func unfoldingUntil() {
        var reads = 0
        let values = unfold(from: 1, until: { $0 == 20 }) { state -> Step in
            reads += 1
            return .success((state * 10, state + 1))
        }
        #expect(values == .success([10, 20]))
        #expect(reads == 2)
    }

    @Test("A failure is the answer, whatever was read before it")
    func unfoldingFailure() {
        let values = unfold(from: 1) { state -> Step in
            state == 3 ? .failure(.damaged) : .success((state, state + 1))
        }
        #expect(values == .failure(.damaged))
    }

    @Test("The first value that is found ends the search, before a failure after it")
    func firstValue() {
        let read = { (number: Int) -> Result<String?, MediaTagsError> in
            number > 2 ? .failure(.damaged) : .success(number == 2 ? "two" : nil)
        }
        #expect([1, 2, 3].firstValue(read) == .success("two"))
        #expect([1, 3, 2].firstValue(read) == .failure(.damaged))
        #expect([1, 1].firstValue(read) == .success(nil))
    }

    @Test("A step after nothing is left out")
    func found() {
        let nothing = Result<Int?, MediaTagsError>.success(nil)
        let one = Result<Int?, MediaTagsError>.success(1)
        #expect(nothing.mapFound { _ in Result<Int, _>.failure(.damaged) } == .success(nil))
        #expect(one.mapFound { .success($0 + 1) } == .success(2))
        #expect(one.flatMapFound { _ in Result<Int?, _>.success(nil) } == .success(nil))
    }
}
