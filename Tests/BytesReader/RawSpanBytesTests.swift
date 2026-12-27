import BytesReader
import Testing

@Suite("Bytes of a span")
struct RawSpanBytesTests {
    @Test("There is no byte before the start or after the end")
    func byte() {
        let bytes: [UInt8] = [1, 2, 3]
        let span = bytes.span.bytes
        #expect([-1, 0, 2, 3].map { span.byte(at: $0) } == [nil, 1, 3, nil])
    }

    @Test(
        "A span starts with its own first bytes, and not with more bytes than it has",
        arguments: [
            ([], true), ([1], true), ([1, 2, 3], true), ([2], false), ([1, 2, 3, 4], false),
        ] as [([UInt8], Bool)])
    func start(prefix: [UInt8], isStart: Bool) {
        let bytes: [UInt8] = [1, 2, 3]
        #expect(bytes.span.bytes.starts(with: prefix) == isStart)
    }

    @Test(
        "One byte that is not zero is enough, and no bytes are all zero",
        arguments: [([], true), ([0, 0], true), ([0, 1], false)] as [([UInt8], Bool)])
    func zeros(bytes: [UInt8], isZero: Bool) {
        #expect(bytes.span.bytes.isZero == isZero)
        #expect([UInt8](bytes.span.bytes) == bytes)
    }
}
