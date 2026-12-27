import FP
import Foundation

/// An error that occurs while the tags of a FLAC file are read or written.
public enum FLACTagsError: Error, Sendable, Equatable, LocalizedError {
    /// A file system operation failed.
    case fileSystem(FileSystemError)
    /// The file at this path is not a FLAC file.
    case notFLAC(String)
    /// The metadata of the FLAC file at this path is damaged.
    case malformed(String)

    /// A description of the error for the user.
    public var errorDescription: String? {
        switch self {
            case .fileSystem(let error): error.localizedDescription
            case .notFLAC(let path): "Not a FLAC file: \(path)"
            case .malformed(let path): "Malformed FLAC metadata in \(path)"
        }
    }
}

/// The metadata blocks at the start of a FLAC file.
struct FLACMetadata: Equatable {
    /// One metadata block, such as the tags or a cover picture.
    struct Block: Equatable {
        /// The number that says what the block contains.
        var type: UInt8
        /// The content of the block, without its header.
        var body: Data
    }

    /// The first four bytes of each FLAC file.
    static let marker = Data("fLaC".utf8)
    /// The type of the block that describes the audio. It is always the first block.
    private static let streamInfoType: UInt8 = 0
    /// The type of a block that only reserves space.
    private static let paddingType: UInt8 = 1
    /// The type of the block with the tags.
    private static let vorbisCommentType: UInt8 = 4
    /// The length that a block cannot reach, because the format stores the length in 24 bits.
    private static let maximumBlockLength = 1 << 24

    /// The blocks in file order.
    let blocks: [Block]
    /// The offset at which the audio starts.
    let audioOffset: Int

    /// A block with its place in the file.
    private struct Located {
        let block: Block
        /// A Boolean value that indicates whether the audio follows this block.
        let isLast: Bool
        /// The offset at which the block ends.
        let end: Int
    }

    /// Parses the metadata at the start of a FLAC file.
    ///
    /// - Parameters:
    ///   - data: The bytes of the file, which can end after the metadata.
    ///   - path: The path of the file, for an error message.
    static func parse(_ data: Data, path: String) -> Result<FLACMetadata, FLACTagsError> {
        guard data.prefix(4) == marker else {
            return .failure(.notFLAC(path))
        }
        // Each header says whether another block follows. The sequence ends after the last block,
        // or after the first block that is damaged.
        let located = sequence(first: block(in: data, at: data.startIndex + 4, path: path)) {
            previous in
            guard case .success(let block) = previous, !block.isLast else {
                return nil
            }
            return Self.block(in: data, at: block.end, path: path)
        }
        return Array(located).traverse { $0 }.flatMap { metadata(from: $0, path: path) }
    }

    /// Reads the metadata from the start of an open file. This does not read the audio.
    ///
    /// - Parameters:
    ///   - file: The file, at its start.
    ///   - path: The path of the file, for an error message.
    static func read(from file: OpenFile, path: String) -> Result<FLACMetadata, FLACTagsError> {
        file.readData(count: marker.count)
            .mapError(FLACTagsError.fileSystem)
            .flatMap { start in
                guard start == marker else {
                    return .failure(.notFLAC(path))
                }
                return readBlocks(from: file, path: path)
                    .flatMap { blocks in parse(start + blocks, path: path) }
            }
    }

    /// Reads the bytes of all blocks, up to the end of the last one.
    private static func readBlocks(from file: OpenFile, path: String) -> Result<
        Data, FLACTagsError
    > {
        var blocks = Data()
        while true {
            let block = readBlock(from: file, path: path)
            guard case .success(let (bytes, isLast)) = block else {
                return block.map { _ in blocks }
            }
            blocks += bytes
            if isLast {
                return .success(blocks)
            }
        }
    }

    /// Reads the bytes of one block with its header.
    private static func readBlock(from file: OpenFile, path: String) -> Result<
        (bytes: Data, isLast: Bool), FLACTagsError
    > {
        let read: (Int) -> Result<Data, FLACTagsError> = { count in
            file.readData(count: count).mapError(FLACTagsError.fileSystem).flatMap { data in
                data.count == count ? .success(data) : .failure(.malformed(path))
            }
        }
        return read(4).flatMap { header in
            let bytes = Array(header)
            let length = Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
            return read(length).map { body in (header + body, bytes[0] & 0x80 != 0) }
        }
    }

    /// Decodes the block at an offset.
    private static func block(in data: Data, at offset: Int, path: String) -> Result<
        Located, FLACTagsError
    > {
        guard offset + 4 <= data.endIndex else {
            return .failure(.malformed(path))
        }
        let header = data[offset]
        let length =
            Int(data[offset + 1]) << 16 | Int(data[offset + 2]) << 8 | Int(data[offset + 3])
        let end = offset + 4 + length
        guard end <= data.endIndex else {
            return .failure(.malformed(path))
        }
        let block = Block(type: header & 0x7F, body: Data(data[offset + 4..<end]))
        return .success(Located(block: block, isLast: header & 0x80 != 0, end: end))
    }

    /// Makes the metadata from its blocks. Fails if the first block does not describe the audio.
    private static func metadata(from located: [Located], path: String) -> Result<
        FLACMetadata, FLACTagsError
    > {
        guard located.first?.block.type == streamInfoType, let last = located.last else {
            return .failure(.malformed(path))
        }
        return .success(FLACMetadata(blocks: located.map(\.block), audioOffset: last.end))
    }

    /// Returns the tags, which are empty if the file has no block with tags.
    ///
    /// - Parameter path: The path of the file, for an error message.
    func comments(path: String) -> Result<VorbisComments, FLACTagsError> {
        guard let block = blocks.first(where: { $0.type == Self.vorbisCommentType }) else {
            return .success(VorbisComments(vendor: "", comments: []))
        }
        return .fromOptional(VorbisComments.decode(block.body), error: .malformed(path))
    }

    /// Returns the metadata with new tags.
    ///
    /// The new block has the place of the old one and keeps the name of the encoder. If there is no
    /// old block, the new block is the second one, because the first must describe the audio.
    ///
    /// - Parameter fields: The names and values of the tags.
    func replacingComments(with fields: [(key: String, value: String)]) -> FLACMetadata {
        let vendor = comments(path: "").map(\.vendor).getOrElse("")
        let block = Block(
            type: Self.vorbisCommentType,
            body: VorbisComments(vendor: vendor, fields: fields).encoded)
        let position = blocks.firstIndex { $0.type == Self.vorbisCommentType } ?? 1
        let others = blocks.filter { $0.type != Self.vorbisCommentType }
        return FLACMetadata(
            blocks: Array(others.prefix(position)) + [block] + others.dropFirst(position),
            audioOffset: audioOffset)
    }

    /// Returns the same metadata with a padding block that fills it to an exact size.
    ///
    /// Metadata of the same size can replace the old metadata in place, so the audio does not move.
    /// The header of a padding block has four bytes, so it cannot fill a gap of one to three bytes.
    ///
    /// - Parameter size: The size of the marker and all blocks, in bytes.
    /// - Returns: The metadata, or `nil` if it cannot have this size.
    func fitted(to size: Int) -> FLACMetadata? {
        let spare = size - Self.encodedSize(of: unpadded)
        if spare == 0 {
            return FLACMetadata(blocks: unpadded, audioOffset: audioOffset)
        }
        return (4..<4 + Self.maximumBlockLength).contains(spare) ? padded(by: spare - 4) : nil
    }

    /// Returns the same metadata with one padding block at the end.
    ///
    /// The padding is space for later changes to the tags.
    ///
    /// - Parameter length: The length of the padding, in bytes.
    func padded(by length: Int) -> FLACMetadata {
        let padding = Block(type: Self.paddingType, body: Data(count: length))
        return FLACMetadata(blocks: unpadded + [padding], audioOffset: audioOffset)
    }

    /// All blocks that are not padding.
    private var unpadded: [Block] {
        blocks.filter { $0.type != Self.paddingType }
    }

    /// Returns the size of the marker and the blocks in a file, in bytes.
    private static func encodedSize(of blocks: [Block]) -> Int {
        blocks.reduce(marker.count) { size, block in size + 4 + block.body.count }
    }

    /// Returns the bytes of the marker and all blocks. The audio must follow them in a file.
    ///
    /// - Parameter path: The path of the file, for an error message.
    func encodedHeader(path: String) -> Result<Data, FLACTagsError> {
        Array(blocks.enumerated())
            .traverse { index, block in
                Self.encode(block, isLast: index == blocks.count - 1, path: path)
            }
            .map { Self.marker + $0.reduce(Data(), +) }
    }

    /// Returns the bytes of one block with its header. Fails if the block is too long.
    private static func encode(_ block: Block, isLast: Bool, path: String) -> Result<
        Data, FLACTagsError
    > {
        let length = block.body.count
        guard length < maximumBlockLength else {
            return .failure(.malformed(path))
        }
        let header: [UInt8] = [
            (isLast ? 0x80 : 0) | block.type,
            UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF),
        ]
        return .success(Data(header) + block.body)
    }
}
