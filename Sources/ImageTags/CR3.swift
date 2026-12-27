import Bytes
import BytesReader
import FP

/// Reads CR3 files, the raw files of newer Canon cameras.
///
/// These files have the structure of an MP4 file. A private box of Canon contains the two EXIF
/// directories, each as a TIFF structure of its own.
enum CR3 {
    /// The identifier at the start of a private box of Canon.
    private static let canon: [UInt8] = [
        0x85, 0xC0, 0xB6, 0x87, 0x82, 0x0F, 0x11, 0xE0,
        0x81, 0x11, 0xF4, 0xCE, 0x46, 0x2B, 0x6A, 0x48,
    ]

    /// Reads the tags of a CR3 file. Each tag is `nil` if the file has no box of Canon.
    static func tags(in file: ByteSection) -> Result<ImageTags, ByteReaderError> {
        file.chunk(named: "moov", layout: .iso)
            .mapFound { movie in movie.chunks(layout: .iso) }
            .flatMap { boxes in (boxes ?? []).firstValue(canonBox) }
            .mapFound(tags(inCanonBox:))
            .map { $0 ?? ImageTags() }
    }

    /// Returns the content of a private box of Canon, or `nil` for any other box.
    private static func canonBox(_ box: Chunk) -> Result<ByteSection?, ByteReaderError> {
        guard box.name == "uuid" else {
            return .success(nil)
        }
        return box.content.decode(at: 0, upTo: canon.count) { $0.starts(with: canon) }
            .flatMap { isCanon in
                isCanon ? box.content.section(from: canon.count).map(\.self) : .success(nil)
            }
    }

    /// Reads the two EXIF directories in the box: `CMT1` for the image and `CMT2` for the details.
    private static func tags(inCanonBox box: ByteSection) -> Result<ImageTags, ByteReaderError> {
        box.chunk(named: "CMT1", layout: .iso).mapFound(TIFFDirectory.first)
            .bind { _ in box.chunk(named: "CMT2", layout: .iso).mapFound(TIFFDirectory.first) }
            .flatMap { image, details in EXIF.tags(image: image, details: details) }
    }
}
