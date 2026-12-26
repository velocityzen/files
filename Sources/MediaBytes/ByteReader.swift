import Foundation

/// The bytes of one file, read a few at a time from any place in it.
///
/// The offsets and lengths a parser asks for come from the file, so a damaged or hostile file
/// can ask for anything. A read outside the file fails, and so does one that takes the file over
/// the limit on what it can cost. Every read costs something, so a parser that a file sends in
/// circles ends too.
package final class ByteReader {
    /// Enough for tags that hold a large cover, which Ogg files can't store apart from the text
    package static let defaultLimit = 16 * 1024 * 1024
    /// What a read costs at least, in bytes: a short one still takes a system call
    package static let minimumCost = 512

    /// The size of the file
    package let size: Int
    private var budget: Int
    /// Fills the buffer from an offset, and returns how many bytes it got
    private let fill: (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>

    /// - Parameter limit: No limit for a reader of parts of other files, which have their own
    init(
        size: Int, limit: Int = .max,
        fill: @escaping (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>
    ) {
        self.size = size
        self.budget = limit
        self.fill = fill
    }

    /// Reads from bytes in memory
    package convenience init(_ data: Data, limit: Int = defaultLimit) {
        self.init(size: data.count, limit: limit) { buffer, offset in
            let start = data.startIndex + offset
            return .success(data[start..<start + buffer.count].copyBytes(to: buffer))
        }
    }

    /// Exactly `count` bytes from `offset`
    package func read(at offset: Int, count: Int) -> Result<Data, MediaTagsError> {
        // Compared without adding the two, which could overflow
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            return .failure(.damaged)
        }
        let cost = max(count, Self.minimumCost)
        guard cost <= budget else {
            return .failure(.tooCostly)
        }
        budget -= cost

        var data = Data(count: count)
        return data.withUnsafeMutableBytes { fill($0, offset) }.flatMap { filled in
            filled == count
                ? .success(data) : .failure(.unreadable("it got shorter while it was read"))
        }
    }
}
