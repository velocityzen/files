import Bytes
import BytesReader
import FP

extension ByteSection {
    /// Returns this section without the zero after each byte with the value 255.
    ///
    /// This goes through the whole section once and keeps none of it in memory, because a tag can
    /// have a very large cover picture. A later read loads only the parts that it needs.
    ///
    /// - Parameter partSize: The number of bytes to load at once.
    func synchronized(partSize: Int = 64 * 1_024) -> Result<ByteSection, ByteReaderError> {
        stride(from: 0, to: size, by: partSize).map(\.self)
            .traverse { start in
                scan(at: max(0, start - 1), upTo: partSize + min(start, 1)).map { bytes in
                    let size = bytes.span.bytes.synchronizedPart(at: start).count
                    return ByteSection(
                        ByteReader(size: size, windowSize: partSize) { target, offset in
                            decode(at: max(0, start - 1), upTo: partSize + min(start, 1)) { bytes in
                                for byte in bytes.synchronizedPart(at: start).dropFirst(offset)
                                    .prefix(target.freeCapacity)
                                {
                                    target.append(byte)
                                }
                            }
                        })
                }
            }
            .flatMap(ByteSection.joined)
    }
}

extension RawSpan {
    /// The bytes without the zero after each byte with the value 255.
    ///
    /// Old players can mistake a byte of 255 in a tag for the start of audio. To prevent this, ID3
    /// adds a zero after it and calls the result unsynchronized. This property removes the zeros.
    var synchronized: [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        var start = 0
        while start < byteCount {
            let end = offset(of: 255, from: start).map { $0 + 1 } ?? byteCount
            extracting(start..<end).withUnsafeBytes { bytes.append(contentsOf: $0) }
            // If there is a byte after `end`, the byte before `end` is 255
            start = byte(at: end) == 0 ? end + 1 : end
        }
        return bytes
    }

    /// The synchronized bytes of a part of a tag.
    ///
    /// If the part is not at the start of the tag, the first byte is the one before the part. It
    /// says whether the part starts with an added zero.
    fileprivate func synchronizedPart(at start: Int) -> ArraySlice<UInt8> {
        synchronized.dropFirst(min(start, 1))
    }
}
