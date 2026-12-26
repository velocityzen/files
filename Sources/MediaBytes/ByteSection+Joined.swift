import Foundation

extension ByteSection {
    /// Parts of a file that belong together, read as one. Some formats cut what they store
    /// into pieces and put them in many places. A read costs what it takes from each piece, so
    /// skipping what is large still costs nothing.
    package init(joining sections: [ByteSection]) {
        let pieces = JoinedSections(sections)
        self.init(ByteReader(size: pieces.size, fill: pieces.read(into:at:)))
    }
}

/// Where each piece starts in the whole
private struct JoinedSections {
    private let sections: [ByteSection]
    /// One for each section, and none is the same as the one before it
    private let starts: [Int]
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
                    data.copyBytes(to: UnsafeMutableRawBufferPointer(rebasing: buffer[filled...]))
                    filled += data.count
            }
            index += 1
        }
        return .success(filled)
    }

    /// The last piece that starts at or before `offset`. A file can have very many pieces, so
    /// this halves what is left instead of going through them.
    private func index(at offset: Int) -> Int {
        var range = 0..<starts.count
        while range.count > 1 {
            let middle = range.lowerBound + range.count / 2
            range = starts[middle] <= offset ? middle..<range.upperBound : range.lowerBound..<middle
        }
        return range.lowerBound
    }
}
