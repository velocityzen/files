import Foundation
import MediaSamples
import Testing

@testable import MediaBytes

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
}
