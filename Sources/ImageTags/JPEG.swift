import Bytes
import BytesReader
import FP

/// Finds the EXIF block in a JPEG file, which is a list of segments and then the pixels.
///
/// This does not use the JPEG layout of the Bytes package, because that layout permits only a few
/// bytes of padding before a marker.
enum JPEG {
    /// The label before an EXIF block.
    ///
    /// The standard has a second zero after it, but some programs write another byte there.
    static let exifLabel = Array("Exif\0".utf8)

    /// The place of the content of a segment. A segment without content has a length of zero.
    private struct Segment {
        var start = 0
        var length = 0
        var isEXIF = false
    }

    /// Finds the first segment that contains an EXIF block.
    ///
    /// - Returns: The block with its label, or `nil` if there is none before the pixels.
    static func exif(in file: ByteSection) -> Result<ByteSection?, ByteReaderError> {
        // A marker of two bytes starts the file
        unfold(from: 2, until: \.isEXIF) { segment(in: file, at: $0) }
            .map { segments in segments.last(where: \.isEXIF) }
            .mapFound { file.section(at: $0.start, count: $0.length) }
    }

    /// Reads the header of the segment at `offset`.
    ///
    /// - Returns: The segment and the offset of the next one, or `nil` if the pixels start here.
    private static func segment(in file: ByteSection, at offset: Int) -> Result<
        (value: Segment, next: Int)?, ByteReaderError
    > {
        file.decode(at: offset, upTo: 10) { header in
            guard header.byte(at: 0) == 0xFF, let marker = header.byte(at: 1) else {
                return .failure(.damaged)
            }
            return switch marker {
                // Padding before a marker, which can have any length
                case 0xFF: .success((Segment(), offset + 1))
                // Markers without content
                case 0x01, 0xD0...0xD8: .success((Segment(), offset + 2))
                // The start of the pixels, and the end of the image
                case 0xDA, 0xD9: .success(nil)
                default:
                    length(in: header).map { length in
                        let isEXIF =
                            marker == 0xE1
                            && header.extracting(droppingFirst: 4).starts(with: exifLabel)
                        return (
                            Segment(start: offset + 4, length: length, isEXIF: isEXIF),
                            offset + 4 + length
                        )
                    }
            }
        }
        .flatMap(\.self)
    }

    /// Returns the length of the content. The length in the header includes its own two bytes.
    private static func length(in header: RawSpan) -> Result<Int, ByteReaderError> {
        .fromOptional(
            header.integer(UInt16.self, at: 2, order: .bigEndian).flatMap {
                $0 >= 2 ? Int($0) - 2 : nil
            },
            error: .damaged)
    }
}
