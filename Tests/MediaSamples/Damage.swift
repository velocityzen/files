import Foundation

/// Something that went wrong with a file. Positions wrap around, so any number is in the file.
package enum Damage: Sendable {
    /// Bytes that have other values, such as a length that is now huge
    case overwrite(at: Int, with: [UInt8])
    case insert([UInt8], at: Int)
    case remove(at: Int, count: Int)
    /// Only the start is left
    case cut(at: Int)

    package func apply(to data: Data) -> Data {
        guard !data.isEmpty else {
            return data
        }
        var bytes = [UInt8](data)
        switch self {
            case .overwrite(let position, let values):
                for (index, value) in values.enumerated() {
                    bytes[(position + index) % bytes.count] = value
                }
            case .insert(let values, let position):
                bytes.insert(contentsOf: values, at: position % bytes.count)
            case .remove(let position, let count):
                let start = position % bytes.count
                bytes.removeSubrange(start..<min(start + count, bytes.count))
            case .cut(let position):
                bytes.removeSubrange((position % bytes.count)...)
        }
        return Data(bytes)
    }
}
