import FP
import Foundation
import MediaBytes

/// An element of EBML, the format that Matroska and WebM files are written in: a number that
/// says what it is, its length, and its content, which can be other elements
struct EBMLElement {
    let identifier: UInt32
    let content: ByteSection
}

extension ByteSection {
    /// The elements one after another, up to the first for which `isLast` is true, or to the end
    func elements(
        until isLast: (EBMLElement) -> Bool = { _ in false }
    ) -> Result<[EBMLElement], MediaTagsError> {
        unfold(from: 0, until: isLast) { offset in
            offset < size ? element(at: offset).map(Optional.some) : .success(nil)
        }
    }

    /// The element at `offset`, and where the next one starts, which is always further on
    func element(at offset: Int) -> Result<(value: EBMLElement, next: Int), MediaTagsError> {
        read(at: offset, upTo: EBMLHeader.longest)
            .flatMap { .fromOptional(EBMLHeader($0), error: .damaged) }
            .bind { header in content(of: header, from: offset + header.length) }
            .map { header, content in
                (
                    EBMLElement(identifier: header.identifier, content: content),
                    offset + header.length + content.size
                )
            }
    }

    private func content(
        of header: EBMLHeader, from start: Int
    ) -> Result<ByteSection, MediaTagsError> {
        let available = size - start
        guard header.canBeOpen, header.contentSize ?? .max > available else {
            return Result.fromOptional(header.contentSize, error: .damaged)
                .flatMap { section(at: start, count: $0) }
        }
        return section(from: start)
    }
}

/// What comes before the content of an element
private struct EBMLHeader {
    /// Four bytes for what the element is, and eight for its length
    static let longest = 12

    let identifier: UInt32
    /// Nil if the program that wrote the file did not know it
    let contentSize: Int?
    let length: Int

    init?(_ bytes: Data) {
        guard let identifier = bytes.ebmlNumber(at: 0), identifier.width <= 4,
            let size = bytes.ebmlNumber(at: identifier.width)
        else {
            return nil
        }
        // What an element is includes the bit that says how wide the number is, and a length
        // does not. A length with every other bit set is not known.
        let widthBit = UInt64(1) << (7 * size.width)
        self.identifier = UInt32(truncatingIfNeeded: identifier.value)
        self.contentSize = size.value == widthBit * 2 - 1 ? nil : Int(size.value - widthBit)
        self.length = identifier.width + size.width
    }

    /// Whether the element can go on to the end of what it is in. A program starts these two
    /// before it knows how long they get, and one that is stopped never writes it.
    var canBeOpen: Bool {
        [Matroska.Identifier.segment, Matroska.Identifier.cluster].contains(identifier)
    }
}

extension Data {
    /// A number of one to eight bytes. The place of the first bit that is set says how many.
    fileprivate func ebmlNumber(at offset: Int) -> (value: UInt64, width: Int)? {
        bytes(at: offset, count: 1)?.first
            .map { $0.leadingZeroBitCount + 1 }
            .flatMap { width in bytes(at: offset, count: width) }
            .flatMap { bytes in
                bytes.first == 0
                    ? nil : (bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }, bytes.count)
            }
    }
}
