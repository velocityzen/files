/// Bytes of numbers, most significant first
package func big(_ value: Int, _ width: Int) -> [UInt8] {
    (0..<width).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
}

package func little(_ value: Int, _ width: Int) -> [UInt8] {
    big(value, width).reversed()
}
