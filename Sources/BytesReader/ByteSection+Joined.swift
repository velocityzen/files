import Foundation

extension ByteSection {
    /// Joins parts of a file so that they read as one section.
    ///
    /// Some formats cut a value into pieces and store the pieces in different places. A read
    /// takes bytes only from the pieces that it needs, so it costs nothing to skip a large piece.
    ///
    /// - Parameter sections: The pieces, in the order in which they belong together.
    package init(joining sections: [ByteSection]) {
        let pieces = JoinedSections(sections)
        self.init(ByteReader(size: pieces.size, fill: pieces.read(into:at:)))
    }
}

/// Pieces of a file, with the offset of each piece in the joined section.
private struct JoinedSections {
    /// The pieces that are not empty.
    private let sections: [ByteSection]
    /// The offset at which each piece starts. No two are equal, because no piece is empty.
    private let starts: [Int]
    /// The total size of all pieces, in bytes.
    let size: Int

    init(_ sections: [ByteSection]) {
        self.sections = sections.filter { $0.size > 0 }
        var end = 0
        self.starts = self.sections.map { section in
            defer { end += section.size }
            return end
        }
        self.size = end
    }

    /// Fills a buffer from an offset, across as many pieces as it takes.
    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int) -> Result<
        Int, MediaTagsError
    > {
        var filled = 0
        var index = self.index(at: offset)
        while filled < buffer.count, sections.indices.contains(index) {
            let start = offset + filled - starts[index]
            switch sections[index].read(at: start, upTo: buffer.count - filled) {
                case .failure(let error): return .failure(error)
                case .success(let data):
                    data.withUnsafeBytes { bytes in
                        UnsafeMutableRawBufferPointer(rebasing: buffer[filled...])
                            .copyMemory(from: bytes)
                    }
                    filled += data.count
            }
            index += 1
        }
        return .success(filled)
    }

    /// Returns the index of the piece that contains `offset`.
    ///
    /// This is a binary search, because a file can have very many pieces.
    private func index(at offset: Int) -> Int {
        var range = 0..<starts.count
        while range.count > 1 {
            let middle = range.lowerBound + range.count / 2
            range = starts[middle] <= offset ? middle..<range.upperBound : range.lowerBound..<middle
        }
        return range.lowerBound
    }
}
