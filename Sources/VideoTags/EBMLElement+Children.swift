import BytesReader
import FP
import Foundation

extension EBMLElement {
    /// Reads the elements in this one.
    ///
    /// This loads the whole content into memory. Use it only for elements that describe the file,
    /// because those are small.
    func children() -> Result<[EBMLElement], MediaTagsError> {
        content.readAll().flatMap { ByteSection(ByteReader($0)).elements() }
    }
}

extension [EBMLElement] {
    /// Reads the bytes of the first element that has an identifier, or `nil` if there is none.
    func bytes(_ identifier: UInt32) -> Result<Data?, MediaTagsError> {
        Result.success(first { $0.identifier == identifier }).mapFound { $0.content.readAll() }
    }

    /// Reads the first element that has an identifier as an integer, or `nil` if there is none.
    func number(_ identifier: UInt32) -> Result<Int?, MediaTagsError> {
        bytes(identifier).map { bytes in bytes.flatMap(\.number) }
    }

    /// Reads the children of all elements that have an identifier, in file order.
    func children(of identifier: UInt32) -> Result<[EBMLElement], MediaTagsError> {
        filter { $0.identifier == identifier }
            .traverse { $0.children() }
            .map { $0.flatMap(\.self) }
    }
}
