import BytesReader
import FP
import Foundation

extension ByteSection {
    /// Returns this section without the zero after each byte with the value 255.
    ///
    /// This goes through the whole section once and keeps none of it in memory, because a tag can
    /// have a very large cover picture. A later read loads only the parts that it needs.
    ///
    /// - Parameter partSize: The number of bytes to load at once.
    func synchronized(partSize: Int = 64 * 1_024) -> Result<ByteSection, MediaTagsError> {
        stride(from: 0, to: size, by: partSize).map(\.self)
            .traverse { start in
                scan(at: max(0, start - 1), upTo: partSize + min(start, 1)).map { bytes in
                    let size = bytes.synchronizedPart(at: start).count
                    return ByteSection(
                        ByteReader(size: size, windowSize: partSize) { buffer, offset in
                            read(at: max(0, start - 1), upTo: partSize + min(start, 1))
                                .map { $0.synchronizedPart(at: start).dropFirst(offset) }
                                .map { $0.copyBytes(to: buffer) }
                        })
                }
            }
            .flatMap(ByteSection.joined)
    }
}

extension Data {
    /// The bytes without the zero after each byte with the value 255.
    ///
    /// Old players can mistake a byte of 255 in a tag for the start of audio. To prevent this, ID3
    /// adds a zero after it and calls the result unsynchronized. This property removes the zeros.
    var synchronized: Data {
        withUnsafeBytes { bytes in
            Data(
                [UInt8](unsafeUninitializedCapacity: bytes.count) { buffer, count in
                    let target = UnsafeMutableRawBufferPointer(buffer)
                    var start = 0
                    while start < bytes.count {
                        let end = bytes.offset(of: 255, from: start).map { $0 + 1 } ?? bytes.count
                        UnsafeMutableRawBufferPointer(rebasing: target[count...])
                            .copyMemory(from: UnsafeRawBufferPointer(rebasing: bytes[start..<end]))
                        count += end - start
                        // If there is a byte after `end`, the byte before `end` is 255
                        start = end < bytes.count && bytes[end] == 0 ? end + 1 : end
                    }
                })
        }
    }

    /// The synchronized bytes of a part of a tag.
    ///
    /// If the part is not at the start of the tag, the first byte is the one before the part. It
    /// says whether the part starts with an added zero.
    fileprivate func synchronizedPart(at start: Int) -> Data {
        synchronized.dropFirst(Swift.min(start, 1))
    }
}
