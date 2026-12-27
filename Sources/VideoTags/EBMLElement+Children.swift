import Bytes
import BytesReader
import FP

extension EBMLElement {
    /// Reads the elements in this one.
    ///
    /// This loads the whole content into memory. Use it only for elements that describe the file,
    /// because those are small.
    func children() -> Result<[EBMLElement], ByteReaderError> {
        content.loaded().flatMap { $0.elements() }
    }
}

extension [EBMLElement] {
    /// Reads the first element that has an identifier, or returns `nil` if there is none.
    ///
    /// - Parameters:
    ///   - identifier: The identifier of the element.
    ///   - decode: Decodes the value from the content of the element.
    func value<Value>(
        _ identifier: UInt32, _ decode: (_ bytes: RawSpan) -> Value?
    ) -> Result<Value?, ByteReaderError> {
        Result.success(first { $0.identifier == identifier })
            .flatMapFound { element in element.content.decode(decode) }
    }

    /// Reads the first element that has an identifier as an integer, or `nil` if there is none.
    func number(_ identifier: UInt32) -> Result<Int?, ByteReaderError> {
        value(identifier) { $0.integer(at: 0, count: $0.byteCount, order: .bigEndian) }
    }

    /// Reads the first element that has an identifier as text, or `nil` if there is none.
    func text(_ identifier: UInt32) -> Result<String?, ByteReaderError> {
        value(identifier) { $0.text(encoding: .utf8) }
    }

    /// Reads the children of all elements that have an identifier, in file order.
    func children(of identifier: UInt32) -> Result<[EBMLElement], ByteReaderError> {
        filter { $0.identifier == identifier }
            .traverse { $0.children() }
            .map { $0.flatMap(\.self) }
    }
}
