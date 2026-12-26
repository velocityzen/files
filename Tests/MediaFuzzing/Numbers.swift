/// Bytes of numbers, most significant first
package func big(_ value: Int, _ width: Int) -> [UInt8] {
    (0..<width).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
}

package func little(_ value: Int, _ width: Int) -> [UInt8] {
    big(value, width).reversed()
}

/// A box of an MP4, QuickTime or HEIC file: its length, its name and its content. A letter such
/// as `©` in the name is one byte.
package func box(_ name: String, _ content: [UInt8], isLong: Bool = false) -> [UInt8] {
    let name = name.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }
    return isLong
        ? big(1, 4) + name + big(content.count + 16, 8) + content
        : big(content.count + 8, 4) + name + content
}
