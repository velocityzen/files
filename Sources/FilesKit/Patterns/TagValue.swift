/// The value that a file has for a tag.
enum TagValue: Sendable, Equatable {
    case text(String)
    case number(TagNumber)

    /// Creates a value from a number.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - digits: The minimum number of digits in a path.
    ///   - biggest: The largest number in the group of files. The default is the number itself.
    static func number(_ value: Int, digits: Int = 2, biggest: Int? = nil) -> TagValue {
        .number(TagNumber(value: value, digits: digits, biggest: biggest ?? value))
    }

    /// The text in a path, if the pattern has no filters for the tag.
    var text: String {
        switch self {
            case .text(let text): text
            case .number(let number): number.text()
        }
    }
}

/// A number that belongs to a group, such as track 3 of an album with 12 tracks.
struct TagNumber: Sendable, Equatable {
    let value: Int
    /// The minimum number of digits in a path.
    let digits: Int
    /// The largest number in the group, which can be the number itself.
    let biggest: Int

    /// Returns the number with zeros in front, so that file names sort by number.
    ///
    /// - Parameter digits: The minimum number of digits. The default is the number of digits that
    ///   the largest number of the group has.
    func text(digits: Int? = nil) -> String {
        let text = String(value)
        let width = digits ?? max(self.digits, String(biggest).count)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }
}
