import FP
import Foundation
import MediaBytes

extension EBMLElement {
    /// The elements in this one, which is read whole. Only for elements with descriptions,
    /// which are small.
    func children() -> Result<[EBMLElement], MediaTagsError> {
        content.readAll().flatMap { ByteSection(ByteReader($0)).elements() }
    }
}

extension [EBMLElement] {
    /// The bytes of the first element of this kind, or nil if there is none
    func bytes(_ identifier: UInt32) -> Result<Data?, MediaTagsError> {
        Result.success(first { $0.identifier == identifier }).mapFound { $0.content.readAll() }
    }

    /// The first element of this kind as a whole number
    func number(_ identifier: UInt32) -> Result<Int?, MediaTagsError> {
        bytes(identifier).map { bytes in bytes.flatMap(\.number) }
    }

    /// The elements in all elements of this kind, in order
    func children(of identifier: UInt32) -> Result<[EBMLElement], MediaTagsError> {
        filter { $0.identifier == identifier }
            .traverse { $0.children() }
            .map { $0.flatMap(\.self) }
    }
}
