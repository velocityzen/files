// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import MediaSamples
import Testing

@testable import BytesReader

/// The reader against an array of the same bytes and a budget kept beside it
@Suite("Byte reader properties", .hegel)
struct ByteReaderProperties {
    struct Read: Sendable {
        var offset: Int
        var count: Int
    }

    static let least = ByteReader.minimumCost

    /// Contents around the least that a read costs. The bytes repeat a short pattern, so a
    /// large size takes few choices.
    static let contents: Gen<[UInt8]> = Hegel.zip(
        Gen.oneOf(
            .int(in: 0...40),
            .element(of: [least - 1, least, least + 1, 1_024, 4_096, 4_097, 20_000, 60_000]),
            .int(in: 0...5_000)),
        Gen.bytes(count: 1...9)
    )
    .map { size, pattern in (0..<size).map { pattern[$0 % pattern.count] } }

    /// Reads inside the file, and reads with offsets and counts that a damaged file can hold:
    /// around both ends, negative, and so large that their sum overflows
    static func reads(size: Int) -> Gen<[Read]> {
        let inside = Gen<Read> { tc in
            let offset = try tc.draw(.int(in: 0...size))
            let left = size - offset
            // A file reads ahead only for short reads
            let count = Gen<Int>.oneOf(.int(in: 0...left), .int(in: 0...min(40, left)))
            return Read(offset: offset, count: try tc.draw(count))
        }
        let anything = Gen<Int>.oneOf(
            .element(of: [0, 1, size - 1, size, size + 1, -1, .max, .max - size, .min]),
            .int(in: 0...(size + 10)), .int())
        return .array(
            of: .oneOf(inside, Hegel.zip(anything, anything).map { Read(offset: $0, count: $1) }),
            count: 0...30)
    }

    /// Too little for one read, enough for a few, and enough for all
    static let limits: Gen<Int> = .oneOf(
        .element(of: [0, least - 1, least, least + 1, 2 * least, 3 * least]),
        .int(in: 0...20_000),
        .element(of: [ByteReader.defaultLimit]))

    static func isInside(_ read: Read, size: Int) -> Bool {
        let (end, overflow) = read.offset.addingReportingOverflow(read.count)
        return read.offset >= 0 && read.count >= 0 && !overflow && end <= size
    }

    /// Each read gives exactly the bytes at its place while the limit allows it, and otherwise
    /// the error for its reason. A read that fails costs nothing.
    /// Safety. Model: the array and the budget left. The bytes come from a slice, whose indices
    /// don't start at zero.
    @Test(.hegel(testCases: 2_000))
    func readsGiveTheirBytesOrTheReason() throws {
        try property(
            reaching: ["read", "read up to the end", "outside", "overflows", "over the limit"]
        ) { tc in
            let contents = try tc.draw(Self.contents, named: "contents")
            let skipped = try tc.draw(.int(in: 0...3), named: "skipped")
            let limit = try tc.draw(Self.limits, named: "limit")
            let reads = try tc.draw(Self.reads(size: contents.count), named: "reads")

            let reader = ByteReader(
                (Data(count: skipped) + Data(contents)).dropFirst(skipped), limit: limit)
            #expect(reader.size == contents.count)
            var left = limit
            for read in reads {
                let result = reader.read(at: read.offset, count: read.count)
                let cost = read.count < Self.least ? Self.least : read.count
                if !Self.isInside(read, size: contents.count) {
                    #expect(result == .failure(.damaged))
                    try tc.event("outside")
                    if read.offset.addingReportingOverflow(read.count).overflow {
                        try tc.event("overflows")
                    }
                } else if cost > left {
                    #expect(result == .failure(.readLimitExceeded))
                    try tc.event("over the limit")
                } else {
                    let end = read.offset + read.count
                    #expect(result.map(Array.init) == .success(Array(contents[read.offset..<end])))
                    left -= cost
                    try tc.event("read")
                    if read.count > 0, end == contents.count {
                        try tc.event("read up to the end")
                    }
                }
            }
        }
    }

    /// A file on disk gives what the same bytes in memory give, for any reads.
    /// Safety. Differential: the property above checks the reader in memory.
    @Test(.hegel(testCases: 300))
    func filesReadAsMemoryDoes() throws {
        try property(reaching: ["read past the start", "failed"]) { tc in
            let contents = try tc.draw(Self.contents, named: "contents")
            let limit = try tc.draw(Self.limits, named: "limit")
            let reads = try tc.draw(Self.reads(size: contents.count), named: "reads")

            let memory = ByteReader(Data(contents), limit: limit)
            let expected = reads.map { memory.read(at: $0.offset, count: $0.count) }
            var results: [Result<Data, MediaTagsError>] = []
            try withTemporaryDirectory { directory in
                let file = directory.appending(path: "contents")
                try Data(contents).write(to: file)
                let path = file.path(percentEncoded: false)
                let withFile = ByteReader.file(at: path, limit: limit)
                let opened = withFile { reader in
                    results = reads.map { reader.read(at: $0.offset, count: $0.count) }
                    return .success(reader.size)
                }
                #expect(opened == .success(contents.count))
            }
            #expect(results == expected)
            for (read, result) in zip(reads, results) {
                switch result {
                    case .success(let data) where read.offset > 0 && !data.isEmpty:
                        try tc.event("read past the start")
                    case .success: break
                    case .failure: try tc.event("failed")
                }
            }
        }
    }
}

#endif
