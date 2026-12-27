import FP
import Foundation

/// The tags of a FLAC file, which have the format of Vorbis comments.
///
/// `MusicTags` has a parser of its own, because the two have different rules. This one keeps each
/// comment in its order, so that a cut can write all of them to the new files. It refuses a block
/// that is not complete. The one in `MusicTags` returns only the values of the tags that it knows,
/// and it does not read the content of other comments, such as a cover picture.
struct VorbisComments: Sendable, Equatable {
    /// The name of the encoder that wrote the file.
    var vendor: String
    /// The tags, each as a text such as `ARTIST=Name`.
    var comments: [String]

    init(vendor: String, comments: [String]) {
        self.vendor = vendor
        self.comments = comments
    }

    /// Creates comments from the names and values of tags.
    init(vendor: String, fields: [(key: String, value: String)]) {
        self.init(vendor: vendor, comments: fields.map { "\($0.key)=\($0.value)" })
    }

    /// The bytes of the comments in a metadata block.
    ///
    /// They contain the encoder, the number of comments, and each comment. The length comes before
    /// each text. All numbers are little-endian and have 32 bits.
    var encoded: Data {
        Self.lengthPrefixed(vendor) + Self.littleEndian(comments.count)
            + comments.map(Self.lengthPrefixed).reduce(Data(), +)
    }

    /// Decodes the content of a metadata block.
    ///
    /// - Returns: The comments, or `nil` if a length is larger than the rest of the block.
    static func decode(_ body: Data) -> VorbisComments? {
        guard let vendor = string(in: body, at: body.startIndex),
            let count = length(in: body, at: vendor.end)
        else {
            return nil
        }
        // Read one text after another, up to the count or the first text that is not complete
        let comments = Array(
            sequence(state: count.end) { offset in
                string(in: body, at: offset).map { comment in
                    offset = comment.end
                    return comment.value
                }
            }
            .prefix(count.value))
        guard comments.count == count.value else {
            return nil
        }
        return VorbisComments(vendor: vendor.value, comments: comments)
    }

    /// Returns the UTF-8 bytes of a text with their number before them.
    private static func lengthPrefixed(_ string: String) -> Data {
        let bytes = Data(string.utf8)
        return littleEndian(bytes.count) + bytes
    }

    /// Returns a number as four little-endian bytes.
    private static func littleEndian(_ value: Int) -> Data {
        withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) }
    }

    /// Reads a number of four bytes. Returns it with the offset after it.
    private static func length(in data: Data, at offset: Int) -> (value: Int, end: Int)? {
        guard offset + 4 <= data.endIndex else {
            return nil
        }
        let value = data[offset..<offset + 4].enumerated().reduce(0) { result, byte in
            result | Int(byte.element) << (8 * byte.offset)
        }
        return (value, offset + 4)
    }

    /// Reads a text with its length before it. Returns it with the offset after it.
    private static func string(in data: Data, at offset: Int) -> (value: String, end: Int)? {
        guard let length = length(in: data, at: offset), length.end + length.value <= data.endIndex
        else {
            return nil
        }
        let bytes = data[length.end..<length.end + length.value]
        return (String(decoding: bytes, as: UTF8.self), length.end + length.value)
    }
}
