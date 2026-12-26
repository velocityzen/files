import FP
import Foundation
import MediaBytes

/// A JPEG file is a row of segments, and then the pixels
enum JPEG {
    /// Two zeros follow, but not every program writes the second one as a zero
    static let exifLabel = Data("Exif\0".utf8)

    /// What a segment holds, and where. A marker without content takes no bytes.
    private struct Segment {
        var start = 0
        var length = 0
        var isEXIF = false
    }

    /// The content of the first segment that holds EXIF, or nil if the pixels start before one
    static func exif(in file: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        // The first marker, of two bytes, starts the file
        unfold(from: 2, until: \.isEXIF) { segment(in: file, at: $0) }
            .map { segments in segments.last(where: \.isEXIF) }
            .mapFound { file.section(at: $0.start, count: $0.length) }
    }

    /// The segment at `offset` and where the next one starts, or nil where the pixels start
    private static func segment(in file: ByteSection, at offset: Int) -> Result<
        (value: Segment, next: Int)?, MediaTagsError
    > {
        file.read(at: offset, upTo: 10).flatMap { header in
            guard header.first == 0xFF, let marker = header.integer(UInt8.self, at: 1, .big) else {
                return .failure(.damaged)
            }
            return switch marker {
                // A marker can have any number of these before it
                case 0xFF: .success((Segment(), offset + 1))
                // Markers without content
                case 0x01, 0xD0...0xD8: .success((Segment(), offset + 2))
                // The pixels, and the end
                case 0xDA, 0xD9: .success(nil)
                default:
                    length(in: header).map { length in
                        let isEXIF =
                            marker == 0xE1 && header.dropFirst(4).starts(with: exifLabel)
                        return (
                            Segment(start: offset + 4, length: length, isEXIF: isEXIF),
                            offset + 4 + length
                        )
                    }
            }
        }
    }

    /// Of the content. The length in the header counts its own two bytes too.
    private static func length(in header: Data) -> Result<Int, MediaTagsError> {
        .fromOptional(
            header.integer(UInt16.self, at: 2, .big).flatMap { $0 >= 2 ? Int($0) - 2 : nil },
            error: .damaged)
    }
}
