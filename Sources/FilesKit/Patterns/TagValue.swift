/// What a file has for a tag
enum TagValue: Sendable, Equatable {
    case text(String)
    case number(TagNumber)

    static func number(_ value: Int, digits: Int = 2, biggest: Int? = nil) -> TagValue {
        .number(TagNumber(value: value, digits: digits, biggest: biggest ?? value))
    }

    /// As a pattern writes it, if the pattern does not say how
    var text: String {
        switch self {
            case .text(let text): text
            case .number(let number): number.text()
        }
    }
}

/// A number that can be one of several, such as track 3 of an album with 12
struct TagNumber: Sendable, Equatable {
    let value: Int
    /// The fewest digits it is written with
    let digits: Int
    /// The biggest of the numbers that it is one of, which can be itself
    let biggest: Int

    /// With zeros in front, so names sort by number: as many digits as the biggest one has, or
    /// as many as the caller asks for
    func text(digits: Int? = nil) -> String {
        let text = String(value)
        let width = digits ?? max(self.digits, String(biggest).count)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }
}
