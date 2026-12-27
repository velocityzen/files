// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Bytes
import BytesReader
import Foundation
import HegelTesting
import Testing

/// What the property tests of every tag library do with damaged files. The nightly run does
/// it with new inputs and ten times the cases.
package enum Fuzzing {
    /// The events that `read` reports, for the property to reach
    package static let outcomes = ["tags", "no tags", "damaged", "wrong kind"]

    /// Reads a sample after some damage, or the start of one sample with the rest of another.
    /// That gives tags or a reason, never a crash, and never costs more than a few reads for
    /// each byte of the file.
    package static func read<Tags: Equatable & Sendable>(
        _ samples: [Data], in formats: [TagFormat<Tags>], empty: Tags, _ tc: TestCase
    ) throws {
        let number = Gen<Int>.int(in: 0...(samples.count - 1))
        let first = samples[try tc.draw(number, named: "sample")]
        let isJoined = try tc.draw(.bool(probability: 0.2), named: "is joined")
        let start =
            isJoined
            ? try join(first, samples[tc.draw(number, named: "goes on as")], tc) : first
        let damage = try tc.draw(.array(of: Damage.any, count: 1...4), named: "damage")
        let file = damage.reduce(start) { $1.apply(to: $0) }

        let readsPerByte = 4
        let limit = ByteReader.minimumCost * (file.count + 1_000) * readsPerByte
        switch readTags(from: ByteReader(file, limit: limit), in: formats) {
            case .success(let tags): try tc.event(tags == empty ? "no tags" : "tags")
            case .failure(.damaged): try tc.event("damaged")
            case .failure(.unsupportedFormat): try tc.event("wrong kind")
            case .failure(let error): Issue.record("\(error)")
        }
    }

    private static func join(_ first: Data, _ second: Data, _ tc: TestCase) throws -> Data {
        let place = try tc.draw(.int(in: 0...600), named: "from")
        return Data(first.prefix(place) + second.dropFirst(place))
    }
}

#endif
