/// What a file has for a tag
enum TagValue: Sendable, Equatable {
    case text(String)
    case number(TagNumber)

    static func number(_ value: Int, digits: Int = 2, total: Int? = nil) -> TagValue {
        .number(TagNumber(value: value, digits: digits, total: total))
    }

    /// As a pattern writes it, if the pattern does not say how
    var text: String {
        switch self {
            case .text(let text): text
            case .number(let number): number.text()
        }
    }
}

/// A number that can be one of several, such as track 3 of 12
struct TagNumber: Sendable, Equatable {
    let value: Int
    /// The fewest digits it is written with
    let digits: Int
    let total: Int?

    /// How many there are, as far as the file says: disc 2 is one of two discs at least
    var count: Int { max(value, total ?? 0) }

    /// With zeros in front, so names sort by number: as many digits as the total has, or as
    /// many as the caller asks for
    func text(digits: Int? = nil) -> String {
        let text = String(value)
        let width = digits ?? max(self.digits, total.map { String($0).count } ?? 0)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }
}
