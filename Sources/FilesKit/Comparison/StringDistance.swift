import Foundation

/// Returns the Levenshtein distance between two strings.
///
/// This is the minimum number of edits that change one string to the other. An edit adds, removes
/// or replaces one character.
///
/// - Parameters:
///   - s1: The first string.
///   - s2: The second string.
/// - Returns: The number of edits, which is 0 for equal strings.
func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
    levenshteinDistance(Array(s1), Array(s2))
}

/// Returns the Levenshtein distance between the characters of two strings.
///
/// The usual algorithm fills a matrix of distances. This function keeps only one row of it.
func levenshteinDistance(_ s1: [Character], _ s2: [Character]) -> Int {
    if s1.isEmpty { return s2.count }
    if s2.isEmpty { return s1.count }

    // row[j] is the distance between the first i characters of s1 and the first j of s2
    var row = Array(0...s2.count)
    for i in 1...s1.count {
        // The distance between the first i - 1 and j - 1 characters
        var diagonal = row[0]
        row[0] = i
        for j in 1...s2.count {
            let cost = s1[i - 1] == s2[j - 1] ? 0 : 1
            let substitution = diagonal + cost
            diagonal = row[j]
            row[j] = min(
                row[j] + 1,  // deletion
                row[j - 1] + 1,  // insertion
                substitution
            )
        }
    }

    return row[s2.count]
}

/// Returns the similarity of two strings.
///
/// - Parameters:
///   - s1: The first string.
///   - s2: The second string.
/// - Returns: A value from 0.0 to 1.0. Equal strings have the similarity 1.0. Strings without a
///   common character have the similarity 0.0.
func stringSimilarity(_ s1: String, _ s2: String) -> Double {
    stringSimilarity(Array(s1), Array(s2))
}

/// Returns the similarity of the characters of two strings, as a value from 0.0 to 1.0.
func stringSimilarity(_ s1: [Character], _ s2: [Character]) -> Double {
    let maxLength = max(s1.count, s2.count)
    return maxLength == 0
        ? 1.0 : similarity(distance: levenshteinDistance(s1, s2), maxLength: maxLength)
}

/// Returns the similarity of two strings with a known distance.
///
/// - Parameters:
///   - distance: The number of edits between the strings.
///   - maxLength: The number of characters in the longer string.
func similarity(distance: Int, maxLength: Int) -> Double {
    if maxLength == 0 {
        return 1.0
    }
    // This rounds only once, so the result is equal to the number that the user typed for the same
    // ratio, such as 0.2 for 1 of 5 characters. `1 - d / n` rounds twice and can be less.
    return Double(maxLength - distance) / Double(maxLength)
}

/// Returns the maximum number of edits between two similar strings, for each length.
///
/// - Parameters:
///   - longest: The maximum length of a string.
///   - threshold: The minimum similarity, from 0.0 to 1.0.
/// - Returns: An array with one limit for each length of the longer string, from 0 to `longest`. A
///   limit of -1 means that no two strings are similar enough.
func editLimits(upTo longest: Int, threshold: Double) -> [Int] {
    (0...max(0, longest)).map { length in
        var limit = length
        while limit >= 0, !(similarity(distance: limit, maxLength: length) >= threshold) {
            limit -= 1
        }
        return limit
    }
}

/// The number of times that each character occurs in a name.
///
/// This gives a lower limit for the distance between two names with only a few operations, so that
/// the slow calculation is necessary for fewer pairs. One edit increases at most one count by one
/// and decreases at most one other count by one. If a name has `n` characters that the other name
/// does not have, there are therefore at least `n` edits.
///
/// The characters are in 32 groups, with one count for each group. Eight counts of 7 bits are in
/// one integer, so one subtraction compares eight counts.
struct CharacterCounts: Sendable {
    /// The maximum length of a name that is counted. Each sum of counts then fits in 7 bits.
    static let longestName = 127

    private var w0: UInt64 = 0
    private var w1: UInt64 = 0
    private var w2: UInt64 = 0
    private var w3: UInt64 = 0
    /// The number of characters in the name.
    let count: Int

    /// Counts the characters of a name.
    ///
    /// A name longer than ``longestName`` is not counted, so it has no lower limit.
    ///
    /// - Parameter codes: The characters, each as a number.
    init(_ codes: some Collection<Int32>) {
        count = codes.count
        guard count <= Self.longestName else {
            return
        }
        for code in codes {
            let group = Int(code) & 31
            let one = UInt64(1) << UInt64((group & 7) * 8)
            switch group >> 3 {
                case 0: w0 += one
                case 1: w1 += one
                case 2: w2 += one
                default: w3 += one
            }
        }
    }

    /// Returns a number of edits that the distance to another name cannot be less than.
    ///
    /// The result is 0 if one of the names is too long.
    func fewestEdits(to other: CharacterCounts) -> Int {
        guard count <= Self.longestName, other.count <= Self.longestName else {
            return 0
        }
        let surplus =
            Self.surplus(w0, other.w0) &+ Self.surplus(w1, other.w1)
            &+ Self.surplus(w2, other.w2) &+ Self.surplus(w3, other.w3)
        // This adds the eight bytes. Each sum is less than 128, so no byte overflows to the next.
        let more = Int((surplus &* 0x0101_0101_0101_0101) >> 56)
        // The counts of a name add up to its length, so this also gives the surplus of the other
        return max(more, more - count + other.count)
    }

    /// Subtracts each byte of `b` from the same byte of `a`. The result is 0 where `b` is larger.
    ///
    /// All bytes must be less than 128. The subtraction first sets the top bit of each byte of `a`,
    /// so that no byte changes the next one. After the subtraction, this bit is still set only
    /// where the byte of `a` is not smaller.
    private static func surplus(_ a: UInt64, _ b: UInt64) -> UInt64 {
        let tops: UInt64 = 0x8080_8080_8080_8080
        let difference = (a | tops) &- b
        let notSmaller = difference & tops
        // This makes 0x7F of each byte whose top bit is set, and 0 of the others
        return difference & (notSmaller &- (notSmaller >> 7))
    }
}

/// Returns the Levenshtein distance between two strings, up to a limit.
///
/// - Parameters:
///   - s1: The characters of the first string, each as a number.
///   - s2: The characters of the second string, each as a number.
///   - limit: The maximum distance.
///   - row: Memory for the calculation. Use the same array for many pairs, to save time.
/// - Returns: The distance, or `nil` if it is larger than the limit.
func levenshteinDistance(
    _ s1: ArraySlice<Int32>, _ s2: ArraySlice<Int32>, limit: Int, row: inout [Int]
) -> Int? {
    if row.count <= s2.count {
        row = Array(repeating: 0, count: s2.count + 1)
    }
    return s1.withUnsafeBufferPointer { s1 in
        s2.withUnsafeBufferPointer { s2 in
            row.withUnsafeMutableBufferPointer { row in
                levenshteinDistance(s1, s2, limit: limit, row: row)
            }
        }
    }
}

/// Returns the Levenshtein distance between two strings, up to a limit.
///
/// Fuzzy matching compares each left name with each right name, so this function must be fast. It
/// reads the characters from their buffers and does less work in three ways:
///
/// - It ignores the characters that both strings have at the start and at the end.
/// - It calculates only the cells near the diagonal of the matrix. All other cells are over the
///   limit.
/// - It stops at the first row in which all cells are over the limit.
///
/// - Parameters:
///   - s1: The characters of the first string, each as a number.
///   - s2: The characters of the second string, each as a number.
///   - limit: The maximum distance.
///   - row: Memory for the calculation, with at least `s2.count + 1` elements.
/// - Returns: The distance, or `nil` if it is larger than the limit.
func levenshteinDistance(
    _ s1: UnsafeBufferPointer<Int32>, _ s2: UnsafeBufferPointer<Int32>, limit: Int,
    row: UnsafeMutableBufferPointer<Int>
) -> Int? {
    guard limit >= 0 else {
        return nil
    }
    var (start1, end1, start2, end2) = (0, s1.count, 0, s2.count)
    while start1 < end1, start2 < end2, s1[start1] == s2[start2] {
        start1 += 1
        start2 += 1
    }
    while start1 < end1, start2 < end2, s1[end1 - 1] == s2[end2 - 1] {
        end1 -= 1
        end2 -= 1
    }
    let (m, n) = (end1 - start1, end2 - start2)
    guard abs(m - n) <= limit else {
        return nil
    }
    if m == 0 || n == 0 {
        return max(m, n)
    }
    precondition(row.count > n, "The row holds fewer cells than the second string has")

    // row[j] is the distance between the first i characters of the first string and the first j
    // characters of the second, without the common start and end. A cell over the limit has the
    // value limit + 1.
    let over = limit + 1
    for j in 0...n {
        row[j] = j <= limit ? j : over
    }
    for i in 1...m {
        let low = max(1, i - limit)
        let high = min(n, i + limit)
        // The cell before the first cell of this row. It is the distance from i characters to an
        // empty string, or it is over the limit.
        var diagonal = row[low - 1]
        var left = low == 1 && i <= limit ? i : over
        row[low - 1] = left
        var smallest = left
        let character = s1[start1 + i - 1]
        for j in low...high {
            let up = row[j]
            var distance = character == s2[start2 + j - 1] ? diagonal : diagonal + 1
            if up + 1 < distance { distance = up + 1 }
            if left + 1 < distance { distance = left + 1 }
            if over < distance { distance = over }
            diagonal = up
            row[j] = distance
            left = distance
            if distance < smallest { smallest = distance }
        }
        if smallest > limit {
            return nil
        }
    }
    return row[n] <= limit ? row[n] : nil
}

/// The maximum length of a pattern for `bitParallelDistance`. Each character needs one bit.
let longestBitParallelPattern = UInt64.bitWidth

/// Returns the Levenshtein distance between a short pattern and a text, up to a limit.
///
/// This is the algorithm of Myers, in the version of Hyyrö for the distance between two strings. It
/// keeps a whole column of the matrix in two integers. Their bits say where a cell is one more or
/// one less than the cell above it. Each character of the text therefore needs only a few
/// operations.
///
/// Fuzzy matching compares one pattern with many texts, so the caller makes the masks only once.
///
/// - Parameters:
///   - patternLength: The number of characters in the pattern, from 1 to 64.
///   - masks: The places of each character in the pattern. Bit `i` of `masks[c]` is set if the
///     character `i` of the pattern has the number `c`. There must be a mask for each character of
///     the text.
///   - text: The characters of the text, each as a number.
///   - limit: The maximum distance.
/// - Returns: The distance, or `nil` if it is larger than the limit.
func bitParallelDistance(
    patternLength: Int, masks: UnsafeBufferPointer<UInt64>, text: UnsafeBufferPointer<Int32>,
    limit: Int
) -> Int? {
    precondition(
        (1...longestBitParallelPattern).contains(patternLength),
        "A bit-parallel pattern holds 1 to 64 characters")
    // The names are the same as in the papers. pv and mv mark the cells that are one more and one
    // less than the cell above. ph and mh mark the cells that are one more and one less than the
    // cell to the left. In the first column, each cell is one more than the cell above.
    var pv = UInt64.max
    var mv: UInt64 = 0
    var distance = patternLength
    let last: UInt64 = 1 << (patternLength - 1)
    for position in text.indices {
        let eq = masks[Int(text[position])]
        let xv = eq | mv
        let xh = (((eq & pv) &+ pv) ^ pv) | eq
        var ph = mv | ~(xh | pv)
        var mh = pv & xh
        if ph & last != 0 {
            distance += 1
        } else if mh & last != 0 {
            distance -= 1
        }
        // The row above the pattern is 0, 1, 2 and so on, so it increases by one in each column
        ph = (ph << 1) | 1
        mh <<= 1
        pv = mh | ~(xv | ph)
        mv = ph & xv
        // Each of the remaining characters can decrease the distance by at most one
        if distance - (text.count - position - 1) > limit {
            return nil
        }
    }
    return distance <= limit ? distance : nil
}
