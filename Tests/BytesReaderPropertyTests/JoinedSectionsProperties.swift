// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import Testing

@testable import BytesReader

@Suite("Joined sections properties", .hegel)
struct JoinedSectionsProperties {
    /// Pieces of a file read as the same bytes in one row do, whatever their order, also where
    /// they are empty or overlap. A read costs what it takes from each piece.
    /// Differential: the reader in memory is checked by its own property.
    @Test(.hegel(testCases: 2_000))
    func piecesReadAsOne() throws {
        try property(reaching: ["one piece", "over pieces", "an empty piece", "outside"]) { tc in
            let file = try tc.draw(.bytes(count: 1...60), named: "file")
            let piece = Gen<Range<Int>> { tc in
                let start = try tc.draw(.int(in: 0...file.count))
                return start..<(try tc.draw(.int(in: start...file.count)))
            }
            let pieces = try tc.draw(.array(of: piece, count: 0...6), named: "pieces")
            let whole = pieces.flatMap { file[$0] }

            let limit = 100 * ByteReader.minimumCost
            let reader = ByteReader(Data(file), limit: limit)
            let joined = try ByteSection.joined(
                pieces.map {
                    try ByteSection(reader).section(at: $0.lowerBound, count: $0.count).get()
                }
            ).get()
            #expect(joined.size == whole.count)

            let reference = ByteSection(ByteReader(Data(whole)))
            let place = Gen<Int>.int(in: -1...(whole.count + 1))
            let offset = try tc.draw(place, named: "offset")
            let count = try tc.draw(place, named: "count")
            let expected = reference.read(at: offset, count: count)
            #expect(joined.read(at: offset, count: count) == expected)

            let ends = pieces.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.count) }
            let touched = zip(ends, ends.dropFirst()).count { start, end in
                max(start, offset) < min(end, offset + count)
            }
            // What is left of the limit shows how many pieces were read
            let isRead = (try? expected.get()) != nil
            let left = 100 - (isRead ? touched : 0)
            let more = (0..<left).allSatisfy { _ in reader.read(at: 0, count: 1).isRead }
            #expect(more)
            #expect(reader.read(at: 0, count: 1) == .failure(.readLimitExceeded))

            if !isRead { try tc.event("outside") }
            if isRead, touched > 0 { try tc.event(touched == 1 ? "one piece" : "over pieces") }
            if pieces.contains(where: \.isEmpty) { try tc.event("an empty piece") }
        }
    }
}

extension Result {
    fileprivate var isRead: Bool {
        if case .success = self { true } else { false }
    }
}

#endif
