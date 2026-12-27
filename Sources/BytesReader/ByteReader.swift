import Foundation

/// Reads parts of one file at any offset, without loading the whole file.
///
/// A parser takes its offsets and lengths from the file itself, so a damaged or hostile file can
/// ask for any part. The reader protects the parser in two ways:
///
/// - A read outside the file fails with ``MediaTagsError/damaged``.
/// - Each read has a cost, and the total cost has a limit. A read over the limit fails with
///   ``MediaTagsError/readLimitExceeded``. A file that sends its parser in circles stops there.
@usableFromInline
package final class ByteReader {
    /// The limit on the total cost of all reads, in bytes, if the caller sets none.
    ///
    /// It is large enough for tags that contain a large cover picture. Ogg files store the cover
    /// together with the text, so the parser must read both.
    @usableFromInline
    package static let defaultLimit = 16 * 1024 * 1024
    /// The lowest cost of one read, in bytes. Even a short read takes time.
    ///
    /// The default limit permits 262,144 short reads, which take less than a second. A valid file
    /// can need many of them. For example, ffmpeg divides the pixels of a PNG file into chunks of
    /// 4 KB, and the parser reads the header of each chunk.
    package static let minimumCost = 64
    /// How much less a byte costs if the parser only looks at it and does not keep it.
    package static let scanDiscount = 32

    /// The size of the file, in bytes.
    package let size: Int
    /// The cost that is left for later reads. Readers of parts in memory share it with the reader
    /// of their file.
    private let budget: ReadBudget
    /// The parts of the source that later reads can take without a call to `fill`.
    ///
    /// Parsers go back to the same few headers again and again, and those can be far from each
    /// other. For example, the index of an MP4 file is one large list with small headers. A reader
    /// in memory keeps all its bytes in the first window.
    private var windows = InlineArray<4, Window>(repeating: Window())
    /// The index of the window that gave the bytes of the last read.
    private var latest = 0
    /// The index of the window that was filled first, and is replaced next.
    private var oldest = 0
    /// The offset where the last read ended.
    private var lastEnd = 0
    /// The number of calls to `fill` in a row that were each far from the read before them.
    private var farFills = 0
    /// The number of bytes that a short read takes from the source, to fill a window.
    ///
    /// The cost of a read does not include the bytes ahead.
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
    package convenience init(
        size: Int, limit: Int = .max, windowSize: Int = 0,
        fill: @escaping (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>
    ) {
        self.init(size: size, budget: ReadBudget(limit), windowSize: windowSize, fill: fill)
    }

    private init(
        size: Int, budget: ReadBudget, windowSize: Int,
        fill: @escaping (UnsafeMutableRawBufferPointer, Int) -> Result<Int, MediaTagsError>
    ) {
        self.size = size
        self.budget = budget
        self.windowSize = windowSize
        self.fill = fill
    }

    /// Creates a reader over bytes in memory.
    package convenience init(_ data: Data, limit: Int = defaultLimit) {
        self.init(data, budget: ReadBudget(limit))
    }

    private convenience init(_ data: Data, budget: ReadBudget) {
        self.init(size: data.count, budget: budget, windowSize: 0) { _, _ in .success(0) }
        windows[0] = Window(data)
    }

    /// Creates a reader over bytes that this reader gave. Its reads count against the same limit.
    func reader(of data: Data) -> ByteReader {
        ByteReader(data, budget: budget)
    }

    /// Reads exactly `count` bytes, starting at `offset`.
    ///
    /// - Parameters:
    ///   - offset: The offset of the first byte.
    ///   - count: The number of bytes.
    ///   - isScan: If this is `true`, the read costs less, because the parser goes through the
    ///     bytes once and does not keep them.
    /// - Returns: The bytes, or a failure if the range is not inside the file, the cost is over
    ///   the limit, or the file cannot be read.
    @usableFromInline
    package func read(
        at offset: Int, count: Int, isScan: Bool = false
    ) -> Result<Data, MediaTagsError> {
        // The sum of the offset and the count can overflow, so compare without it
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            return .failure(.damaged)
        }
        let cost = max(isScan ? count / Self.scanDiscount : count, Self.minimumCost)
        guard cost <= budget.left else {
            return .failure(.readLimitExceeded)
        }
        budget.left -= cost

        let isNear = (-windowSize...windowSize).contains(offset - lastEnd)
        lastEnd = offset + count
        if let data = kept(at: offset, count: count) {
            return .success(data)
        }
        farFills = isNear ? 0 : farFills + 1
        // After many large steps the next step is probably as large, and does not use a window
        let isAhead = count < windowSize && farFills <= 2 * windows.count
        var data = Data(count: isAhead ? max(count, min(windowSize, size - offset)) : count)
        return data.withUnsafeMutableBytes { fill($0, offset) }.flatMap { filled in
            guard filled >= count else {
                return .failure(.unreadable("it got shorter while it was read"))
            }
            guard isAhead else {
                return .success(data)
            }
            windows[oldest] = Window(data.prefix(filled), at: offset)
            latest = oldest
            oldest = (oldest + 1) % windows.count
            return .success(data.prefix(count))
        }
    }

    /// Returns the bytes from a window, or `nil` if no window has them all.
    ///
    /// The range must be inside the source, so that the sum of the offset and the count is valid.
    private func kept(at offset: Int, count: Int) -> Data? {
        for step in windows.indices {
            // Most reads are close to the last one, so its window comes first
            let index = (latest + step) % windows.count
            let range = windows[index].range
            // This looks only at the numbers, because a use of the bytes counts a reference
            if range.lowerBound <= offset, offset + count <= range.upperBound {
                latest = index
                return windows[index].bytes(at: offset - range.lowerBound, count: count)
            }
        }
        return nil
    }
}

/// The cost that is left for all later reads of one file, in bytes.
private final class ReadBudget {
    var left: Int

    init(_ limit: Int) {
        self.left = limit
    }
}

/// A part of a source that is in memory.
private struct Window {
    /// The offsets of the bytes in the source.
    let range: Range<Int>
    private let bytes: Data

    init(_ bytes: Data = Data(), at start: Int = 0) {
        self.range = start..<start + bytes.count
        self.bytes = bytes
    }

    /// Returns `count` bytes, starting at `offset` in the window.
    ///
    /// `Data` keeps up to 14 bytes in the value itself. A slice refers to the memory of the whole,
    /// and each use of it then counts references. For a header, a copy costs less.
    func bytes(at offset: Int, count: Int) -> Data {
        let start = bytes.startIndex + offset
        return count > 14
            ? bytes[start..<start + count]
            : bytes.withUnsafeBytes { bytes in
                Data(UnsafeRawBufferPointer(rebasing: bytes[offset..<offset + count]))
            }
    }
}
