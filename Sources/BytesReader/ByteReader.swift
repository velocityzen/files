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
    /// The bytes that later reads can take without a call to `fill`.
    ///
    /// A reader in memory keeps all its bytes here.
    private var window = Data()
    /// The offset of the first byte in `window`.
    private var windowStart = 0
    /// The offset where the last read ended.
    private var lastEnd = 0
    /// The number of bytes that a short read takes from the source, to fill `window`.
    ///
    /// Parsers go from one header to the next, and often several headers are in one window. Only
    /// a read near the end of the last one fills the window. After a step over a large part, the
    /// next step is often as large, and it would not use the window. The cost of a read does not
    /// include the bytes ahead.
    private let windowSize: Int
    /// Fills a buffer from an offset and returns the number of bytes it read.
    private let fill: (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>

    /// Creates a reader over any source of bytes.
    ///
    /// - Parameters:
    ///   - size: The number of bytes in the source.
    ///   - limit: The total cost of the reads that this reader permits. The default is no limit,
    ///     for a source whose parts come from readers with limits of their own.
    ///   - windowSize: The number of bytes to read ahead. The default is zero, for a source
    ///     where each byte has a cost.
    ///   - fill: Fills a buffer from an offset and returns the number of bytes it read.
    init(
        size: Int, limit: Int = .max, windowSize: Int = 0,
        fill: @escaping (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>
    ) {
        self.size = size
        self.budget = limit
        self.windowSize = windowSize
        self.fill = fill
    }

    /// Creates a reader over bytes in memory.
    package convenience init(_ data: Data, limit: Int = defaultLimit) {
        self.init(size: data.count, limit: limit) { _, _ in .success(0) }
        window = data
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

        let isNear = (-windowSize...windowSize).contains(offset - lastEnd)
        lastEnd = offset + count
        if let data = window.part(at: offset - windowStart, count: count) {
            return .success(data)
        }
        let isAhead = isNear && count < windowSize
        var data = Data(count: isAhead ? max(count, min(windowSize, size - offset)) : count)
        return data.withUnsafeMutableBytes { fill($0, offset) }.flatMap { filled in
            guard filled >= count else {
                return .failure(.unreadable("it got shorter while it was read"))
            }
            guard isAhead else {
                return .success(data)
            }
            window = data.prefix(filled)
            windowStart = offset
            return .success(data.prefix(count))
        }
    }
}

extension Data {
    /// Returns exactly `count` bytes, starting at `offset`, or `nil` if they are not all there.
    ///
    /// `Data` keeps up to 14 bytes in the value itself. A slice refers to the memory of the whole,
    /// and each use of it then counts references. For a header, a copy costs less.
    fileprivate func part(at offset: Int, count: Int) -> Data? {
        guard count <= 14 else {
            return bytes(at: offset, count: count)
        }
        guard offset >= 0, count >= 0, offset <= self.count, count <= self.count - offset else {
            return nil
        }
        return withUnsafeBytes { bytes in
            Data(UnsafeRawBufferPointer(rebasing: bytes[offset..<offset + count]))
        }
    }
}
