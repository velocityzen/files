import Foundation
import MediaSamples
import Testing

@testable import BytesReader

@Suite("Byte reader")
struct ByteReaderTests {
    @Test("Every sample reads as the bytes it holds", arguments: MediaSamples.Kind.allCases)
    func samples(kind: MediaSamples.Kind) throws {
        let names = try MediaSamples.names(kind)
        #expect(!names.isEmpty)
        for name in names {
            let path = MediaSamples.path(name, kind)
            let contents = try Data(contentsOf: URL(filePath: path))
            let withFile = ByteReader.file(at: path)
            let read = withFile { $0.read(at: 0, count: $0.size) }
            #expect(read == .success(contents), "\(name)")
        }
    }

    @Test("What is not a file fails, a pipe without waiting for someone to write to it")
    func notFiles() throws {
        try withTemporaryDirectory { directory in
            let read = { (path: String) in
                let withFile = ByteReader.file(at: path)
                return withFile { $0.read(at: 0, count: 0) }
            }
            let missing = directory.appending(path: "missing").path(percentEncoded: false)
            #expect(read(missing) == .failure(.unreadable("no such file or directory")))

            let folder = directory.path(percentEncoded: false)
            #expect(read(folder) == .failure(.unreadable("it is not a file")))

            let pipe = directory.appending(path: "pipe").path(percentEncoded: false)
            try #require(mkfifo(pipe, 0o600) == 0)
            #expect(read(pipe) == .failure(.unreadable("it is not a file")))
        }
    }

    @Test("A file that gets shorter while it is read fails, and gives no made-up bytes")
    func shrinking() throws {
        try withTemporaryDirectory { directory in
            let file = directory.appending(path: "shrinking")
            try Data(repeating: 7, count: 100).write(to: file)
            let path = file.path(percentEncoded: false)
            let withFile = ByteReader.file(at: path)
            let read = withFile { reader in
                truncate(path, 40) == 0
                    ? reader.read(at: 0, count: 100) : .failure(.unreadable("not truncated"))
            }
            #expect(read == .failure(.unreadable("it got shorter while it was read")))
        }
    }

    @Test("A parser that a file sends in circles ends")
    func circles() {
        let reader = ByteReader(Data(count: 10), limit: 100 * ByteReader.minimumCost)
        let reads = sequence(first: reader.read(at: 0, count: 1)) { previous in
            (try? previous.get()) == nil ? nil : reader.read(at: 0, count: 1)
        }
        #expect(Array(reads.prefix(1_000)).count == 101)
    }

    /// Reads `places` of a source of 20,000 bytes that reads 100 bytes ahead.
    ///
    /// - Returns: The ranges that the reader took from the source.
    private func taken(byReading places: [Range<Int>]) -> [Range<Int>] {
        var taken: [Range<Int>] = []
        let reader = ByteReader(size: 20_000, windowSize: 100) { buffer, offset in
            taken.append(offset..<offset + buffer.count)
            for index in buffer.indices {
                buffer[index] = UInt8((offset + index) % 251)
            }
            return .success(buffer.count)
        }
        for place in places {
            let expected = Data(place.map { UInt8($0 % 251) })
            #expect(reader.read(at: place.lowerBound, count: place.count) == .success(expected))
        }
        return taken
    }

    @Test("Short reads that are close together take one read of the source")
    func readsAhead() {
        #expect(taken(byReading: [0..<8, 8..<16, 90..<100, 4..<12]) == [0..<100])
        #expect(taken(byReading: [0..<8, 96..<104, 104..<110]) == [0..<100, 96..<196])
    }

    @Test("A parser that goes around between four places reads each place once")
    func keepsFourPlaces() {
        let places = [0..<8, 5_000..<5_016, 9_000..<9_016, 15_000..<15_016]
        let taken = taken(byReading: places + places.reversed() + places)
        #expect(taken == [0..<100, 5_000..<5_100, 9_000..<9_100, 15_000..<15_100])
    }

    @Test("A fifth place replaces the oldest one")
    func replacesTheOldestPlace() {
        let places = [0, 2_000, 4_000, 6_000, 8_000].map { $0..<$0 + 16 }
        let taken = taken(byReading: places + [places[1], places[0]])
        #expect(taken == (places + [places[0]]).map { $0.lowerBound..<$0.lowerBound + 100 })
    }

    @Test("After many large steps, a read takes only its own bytes")
    func stopsReadingAhead() {
        let places = (0..<12).map { $0 * 1_000..<$0 * 1_000 + 16 }
        let taken = taken(byReading: places + [11_016..<11_020, 11_020..<11_030])
        #expect(taken.map(\.count) == Array(repeating: 100, count: 9) + [16, 16, 16, 100])
    }

    @Test("A long read takes only its own bytes, and no read goes past the end")
    func readsNoMoreThanNeeded() {
        #expect(taken(byReading: [0..<150]) == [0..<150])
        #expect(taken(byReading: [0..<8, 19_990..<19_994]) == [0..<100, 19_990..<20_000])
    }
}
