import BytesReader
import FP
import Foundation

/// One element of an EBML file.
///
/// EBML is the binary format on which Matroska and WebM files are based. An element has an
/// identifier, a length and a content. The content can be a value or a list of other elements.
struct EBMLElement {
    /// The number that says what the element is. See ``Matroska/Identifier``.
    let identifier: UInt32
    /// The bytes of the element, without its header.
    let content: ByteSection
    /// A Boolean value that indicates whether the content continues to the end of the parent,
    /// because its length is not known or too large.
    ///
    /// If this is the segment, the file can end early.
    var isOpen = false
}

extension ByteSection {
    /// Lists the elements that follow one another in this section.
    ///
    /// This reads only the headers of the elements.
    ///
    /// - Parameters:
    ///   - canEndEarly: If this is `true`, the list ends before an element of which a part is
    ///     missing. The default is a failure.
    ///   - isLast: Returns `true` for the last element to list. The default lists all.
    func elements(
        canEndEarly: Bool = false, until isLast: (EBMLElement) -> Bool = { _ in false }
    ) -> Result<[EBMLElement], MediaTagsError> {
        unfold(from: 0, until: isLast) { offset in
            offset < size ? element(at: offset, canEndEarly: canEndEarly) : .success(nil)
        }
    }

    /// Reads the header of the element at `offset`.
    ///
    /// - Parameters:
    ///   - offset: The offset of the element.
    ///   - canEndEarly: If this is `true`, the result is `nil` for an element that continues after
    ///     the end of this section. If it is `false`, this is a failure.
    /// - Returns: The element and the offset of the next one, which is always larger than `offset`.
    func element(at offset: Int, canEndEarly: Bool) -> Result<
        (value: EBMLElement, next: Int)?, MediaTagsError
    > {
        read(at: offset, upTo: EBMLHeader.longest).flatMap { bytes in
            guard let header = EBMLHeader(bytes) else {
                // Only the last bytes of the section can be too few for a header
                return canEndEarly && bytes.count < EBMLHeader.longest
                    ? .success(nil) : .failure(.damaged)
            }
            let start = offset + header.length
            let isTooLong = header.contentSize.map { $0 > size - start }
            if isTooLong == true, !header.canBeOpen, canEndEarly {
                return .success(nil)
            }
            let isOpen = header.canBeOpen && isTooLong != false
            return Result.fromOptional(isOpen ? size - start : header.contentSize, error: .damaged)
                .flatMap { count in section(at: start, count: count) }
                .map { content in
                    (
                        EBMLElement(
                            identifier: header.identifier, content: content, isOpen: isOpen),
                        start + content.size
                    )
                }
        }
    }

    /// Reads the identifier of the element at `offset`, or `nil` if no element can be there.
    func identifier(at offset: Int) -> Result<UInt32?, MediaTagsError> {
        guard offset < size else {
            return .success(nil)
        }
        return read(at: offset, upTo: EBMLHeader.longest).map { EBMLHeader($0)?.identifier }
    }
}

/// The header of an element, which is its identifier and the length of its content.
private struct EBMLHeader {
    /// The maximum length of a header: four bytes for the identifier and eight for the length.
    static let longest = 12

    let identifier: UInt32
    /// The size of the content in bytes, or `nil` if the file says that it is not known.
    let contentSize: Int?
    /// The length of the header itself, in bytes.
    let length: Int

    /// Decodes a header. The result is `nil` if the bytes are not a valid header.
    init?(_ bytes: Data) {
        guard let identifier = bytes.ebmlNumber(at: 0), identifier.width <= 4,
            let size = bytes.ebmlNumber(at: identifier.width)
        else {
            return nil
        }
        // The highest bit that is set says how wide a number is. This bit is part of an
        // identifier, but not of a length. If all other bits of a length are set, the length is
        // not known.
        let widthBit = UInt64(1) << (7 * size.width)
        self.identifier = UInt32(truncatingIfNeeded: identifier.value)
        self.contentSize = size.value == widthBit * 2 - 1 ? nil : Int(size.value - widthBit)
        self.length = identifier.width + size.width
    }

    /// A Boolean value that indicates whether the element can continue to the end of its parent.
    ///
    /// A program starts a segment or a cluster before it knows the length. If the program is
    /// interrupted, it never writes the correct length.
    var canBeOpen: Bool {
        [Matroska.Identifier.segment, Matroska.Identifier.cluster].contains(identifier)
    }
}

extension Data {
    /// Reads a number of variable width, from one to eight bytes.
    ///
    /// The position of the highest bit that is set gives the width. The value includes this bit.
    fileprivate func ebmlNumber(at offset: Int) -> (value: UInt64, width: Int)? {
        withUnsafeBytes { bytes in
            guard bytes.indices.contains(offset), bytes[offset] != 0 else {
                return nil
            }
            let width = bytes[offset].leadingZeroBitCount + 1
            guard width <= bytes.count - offset else {
                return nil
            }
            return (bytes[offset..<offset + width].reduce(0) { $0 << 8 | UInt64($1) }, width)
        }
    }
}
