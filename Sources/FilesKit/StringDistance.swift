import Foundation

/// Calculates the Levenshtein distance between two strings
/// - Parameters:
///   - s1: First string
///   - s2: Second string
/// - Returns: The minimum number of single-character edits needed to transform s1 into s2
func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
    levenshteinDistance(Array(s1), Array(s2))
}

/// The Levenshtein distance between two strings' characters, keeping one row of the
/// distance matrix
func levenshteinDistance(_ s1: [Character], _ s2: [Character]) -> Int {
    // Early returns for edge cases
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

/// Calculates similarity between two strings as a value between 0 and 1
/// - Parameters:
///   - s1: First string
///   - s2: Second string
/// - Returns: Similarity score where 1.0 means identical and 0.0 means completely different
func stringSimilarity(_ s1: String, _ s2: String) -> Double {
    stringSimilarity(Array(s1), Array(s2))
}

/// Similarity between two strings' characters, see `stringSimilarity(_:_:)`
func stringSimilarity(_ s1: [Character], _ s2: [Character]) -> Double {
    let maxLength = max(s1.count, s2.count)
    return maxLength == 0
        ? 1.0 : similarity(distance: levenshteinDistance(s1, s2), maxLength: maxLength)
}

/// The similarity of two strings `distance` apart, the longer `maxLength` characters long
func similarity(distance: Int, maxLength: Int) -> Double {
    if maxLength == 0 {
        return 1.0
    }
    // One rounding, of the exact ratio: a pair exactly as alike as a threshold the user
    // typed, such as 1 of 5 characters at 0.2, gets that threshold's value. `1 - d / n`
    // rounds twice and can fall just below it.
    return Double(maxLength - distance) / Double(maxLength)
}

/// For each length of the longer string, from 0 to `longest`, the most edits two strings can
/// be apart and still be at least `threshold` alike, or -1 when no two are. Fewer edits are
/// never less alike, so every distance up to the limit is alike enough.
func editLimits(upTo longest: Int, threshold: Double) -> [Int] {
    (0...max(0, longest)).map { length in
        var limit = length
        while limit >= 0, !(similarity(distance: limit, maxLength: length) >= threshold) {
            limit -= 1
        }
        return limit
    }
}

/// How often each character occurs in a name, for a bound on the edit distance that costs a
/// few integer operations. A character added, removed or changed moves at most one count up
/// and one down, so the characters one name has more of than the other, on the side with
/// more, are never more edits than the distance. Characters are counted in 32 groups by
/// their number, which keeps that true, eight 7-bit counts to a word, so one subtraction
/// compares eight counts.
struct CharacterCounts: Sendable {
    /// The longest name counted: every count, and every sum of counts, fits in 7 bits
    static let longestName = 127

    private var w0: UInt64 = 0
    private var w1: UInt64 = 0
    private var w2: UInt64 = 0
    private var w3: UInt64 = 0
    /// How many characters the name has
    let count: Int

    /// Counts the characters of a name, as numbers. A name longer than `longestName` is not
    /// counted, and gets no bound.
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

    /// The fewest edits between this name and `other`: how many characters the one has more
    /// of than the other, on the side with more. It is 0 when either name is too long to
    /// count.
    func fewestEdits(to other: CharacterCounts) -> Int {
        guard count <= Self.longestName, other.count <= Self.longestName else {
            return 0
        }
        let surplus =
            Self.surplus(w0, other.w0) &+ Self.surplus(w1, other.w1)
            &+ Self.surplus(w2, other.w2) &+ Self.surplus(w3, other.w3)
        // The eight bytes summed into the top one. Each sum on the way is at most the name's
        // length, under 128, so no byte carries into the next.
        let more = Int((surplus &* 0x0101_0101_0101_0101) >> 56)
        // The counts of each name add up to its length, so the other has this many more
        return max(more, more - count + other.count)
    }

    /// Each byte of `a` less the same byte of `b`, or 0 where `b`'s is larger, for bytes under
    /// 128. Each byte's top bit is set first, so no borrow crosses into the next byte, and it
    /// is still set afterward exactly where `a`'s byte is not the smaller.
    private static func surplus(_ a: UInt64, _ b: UInt64) -> UInt64 {
        let tops: UInt64 = 0x8080_8080_8080_8080
        let difference = (a | tops) &- b
        let notSmaller = difference & tops
        // 0x7F in each byte whose top bit is set, 0 in the others
        return difference & (notSmaller &- (notSmaller >> 7))
    }
}

/// The Levenshtein distance between two strings whose characters are numbers, one number for
/// each distinct `Character`, when it is at most `limit`, or nil when it is more. `row` is
/// scratch space, kept from one pair to the next.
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

/// The Levenshtein distance between two strings whose characters are numbers, when it is at
/// most `limit`, or nil when it is more. Fuzzy matching compares every left name with every
/// right name, so this one takes the characters where they are and touches no reference.
///
/// Characters the strings share at the start or the end cost no edit, so only what lies
/// between them is compared. The cells more than `limit` from the diagonal are left out, as
/// they cost more than `limit` edits, and it stops at the first row whose cells all do, so a
/// pair far apart costs a few rows. `row` must hold at least `s2.count + 1` cells.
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

    // A cell past the limit counts as limit + 1, as every path through it costs more.
    // row[j] is the distance between the first i characters of the first string's middle
    // and the first j of the second's, for the j within the limit of i.
    let over = limit + 1
    for j in 0...n {
        row[j] = j <= limit ? j : over
    }
    for i in 1...m {
        let low = max(1, i - limit)
        let high = min(n, i + limit)
        // The cell before the first in this row's band: the distance from i characters to
        // none, or a cell past the limit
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

/// The most characters a pattern of `bitParallelDistance` can have: one bit of a word each
let longestBitParallelPattern = UInt64.bitWidth

/// The Levenshtein distance from a pattern of 1 to 64 characters to a text, when it is at most
/// `limit`, or nil when it is more, by Myers' bit-parallel algorithm as Hyyrö gives it for the
/// distance between two strings. A column of the distance matrix is kept as the steps up and
/// down between its cells, one bit for each of the pattern's characters, so each character of
/// the text costs a few word operations, whatever the limit.
///
/// `masks[c]` has bit i set where the pattern's character i is number c, and no other bits,
/// for every number c the text holds. Fuzzy matching sets one pattern's masks and compares it
/// with many texts. Each character of the text moves the distance by one at most, so it stops
/// once the distance so far, less the characters left, is past the limit.
func bitParallelDistance(
    patternLength: Int, masks: UnsafeBufferPointer<UInt64>, text: UnsafeBufferPointer<Int32>,
    limit: Int
) -> Int? {
    precondition(
        (1...longestBitParallelPattern).contains(patternLength),
        "A bit-parallel pattern holds 1 to 64 characters")
    // The names are the papers': pv and mv mark the cells one more and one less than the cell
    // above, ph and mh the cells one more and one less than the cell to their left. At first
    // each cell of the column is one more than the one above.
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
        // The row above the pattern is 0, 1, 2 and so on: one more in every column
        ph = (ph << 1) | 1
        mh <<= 1
        pv = mh | ~(xv | ph)
        mv = ph & xv
        if distance - (text.count - position - 1) > limit {
            return nil
        }
    }
    return distance <= limit ? distance : nil
}
