import Foundation

/// Reads parts of one file at any offset, without loading the whole file.
///
/// A parser takes its offsets and lengths from the file itself, so a damaged or hostile file can
/// ask for any part. The reader protects the parser in two ways:
///
/// - A read outside the file fails with ``MediaTagsError/damaged``.
/// - Each read has a cost, and the total cost has a limit. A read over the limit fails with
///   ``MediaTagsError/readLimitExceeded``. A file that sends its parser in circles stops there.
package final class ByteReader {
    /// The limit on the total cost of all reads, in bytes, if the caller sets none.
    ///
    /// It is large enough for tags that contain a large cover picture. Ogg files store the cover
    /// together with the text, so the parser must read both.
    package static let defaultLimit = 16 * 1024 * 1024
    /// The lowest cost of one read, in bytes. Even a short read takes a system call.
    package static let minimumCost = 512

    /// The size of the file, in bytes.
    package let size: Int
    /// The cost that is left for later reads, in bytes.
    private var budget: Int
    /// Fills a buffer from an offset and returns the number of bytes it read.
    private let fill: (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>

    /// Creates a reader over any source of bytes.
    ///
    /// - Parameters:
    ///   - size: The number of bytes in the source.
    ///   - limit: The total cost of the reads that this reader permits. The default is no limit,
    ///     for a source whose parts come from readers with limits of their own.
    ///   - fill: Fills a buffer from an offset and returns the number of bytes it read.
    init(
        size: Int, limit: Int = .max,
        fill: @escaping (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>
    ) {
        self.size = size
        self.budget = limit
        self.fill = fill
    }

    /// Creates a reader over bytes in memory.
    package convenience init(_ data: Data, limit: Int = defaultLimit) {
        self.init(size: data.count, limit: limit) { buffer, offset in
            let start = data.startIndex + offset
            return .success(data[start..<start + buffer.count].copyBytes(to: buffer))
        }
    }

    /// Reads exactly `count` bytes, starting at `offset`.
    ///
    /// - Returns: The bytes, or a failure if the range is not inside the file, the cost is over
    ///   the limit, or the file cannot be read.
    package func read(at offset: Int, count: Int) -> Result<Data, MediaTagsError> {
        // The sum of the offset and the count can overflow, so compare without it
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            return .failure(.damaged)
        }
        let cost = max(count, Self.minimumCost)
        guard cost <= budget else {
            return .failure(.readLimitExceeded)
        }
        budget -= cost

        var data = Data(count: count)
        return data.withUnsafeMutableBytes { fill($0, offset) }.flatMap { filled in
            filled == count
                ? .success(data) : .failure(.unreadable("it got shorter while it was read"))
        }
    }
}
