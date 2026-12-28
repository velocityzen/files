import Bytes
import FP

/// Finds the EXIF block in a JPEG file, which is a list of segments and then the pixels.
enum JPEG {
    /// The label before an EXIF block.
    ///
    /// The standard has a second zero after it, but some programs write another byte there.
    static let exifLabel = Array("Exif\0".utf8)

    /// The marker of a segment that can contain an EXIF block. Other programs use it too.
    private static let exifMarker = ChunkName(code: 0xFFE1)
    /// The start of the pixels, and the end of the image.
    private static let lastMarkers = [0xFFDA, 0xFFD9].map(ChunkName.init(code:))

    /// Finds the first segment that contains an EXIF block.
    ///
    /// - Returns: The block with its label, or `nil` if there is none before the pixels.
    static func exif(in file: ByteSection) -> Result<ByteSection?, ByteReaderError> {
        // A segment that cannot be read also ends the list, so that the result is its error
        file.chunks(layout: .jpeg) { segment in
            lastMarkers.contains(segment.name) || isEXIF(segment) != .success(false)
        }
        .flatMap { segments in
            // Without the pixels, a part of the file is missing
            guard let last = segments.last else {
                return .failure(.damaged)
            }
            return lastMarkers.contains(last.name)
                ? .success(nil)
                : isEXIF(last).flatMap { $0 ? .success(last.content) : .failure(.damaged) }
        }
    }

    /// Finds out whether a segment contains an EXIF block.
    private static func isEXIF(_ segment: Chunk) -> Result<Bool, ByteReaderError> {
        segment.name == exifMarker
            ? segment.content.decode(upTo: exifLabel.count) { $0.starts(with: exifLabel) }
            : .success(false)
    }
}
