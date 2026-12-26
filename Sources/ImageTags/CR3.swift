import FP
import Foundation
import MediaBytes

/// CR3, the raw files of newer Canon cameras. They are built as movies are, and Canon keeps
/// the two directories of EXIF in a box of its own, each as a TIFF structure.
enum CR3 {
    /// The number that says that a box of no standard kind is from Canon
    private static let canon = Data([
        0x85, 0xC0, 0xB6, 0x87, 0x82, 0x0F, 0x11, 0xE0,
        0x81, 0x11, 0xF4, 0xCE, 0x46, 0x2B, 0x6A, 0x48,
    ])

    static func tags(in file: ByteSection) -> Result<ImageTags, MediaTagsError> {
        file.chunk("moov", .iso)
            .mapFound { movie in movie.chunks(.iso) }
            .flatMap { boxes in (boxes ?? []).firstValue(canonBox) }
            .mapFound(tags(inCanonBox:))
            .map { $0 ?? ImageTags() }
    }

    /// What follows the number in a box from Canon, or nil for any other box
    private static func canonBox(_ box: Chunk) -> Result<ByteSection?, MediaTagsError> {
        guard box.name == "uuid" else {
            return .success(nil)
        }
        return box.content.read(at: 0, upTo: canon.count).flatMap { number in
            number == canon ? box.content.section(from: canon.count).map(\.self) : .success(nil)
        }
    }

    private static func tags(inCanonBox box: ByteSection) -> Result<ImageTags, MediaTagsError> {
        box.chunk("CMT1", .iso).mapFound(TIFFDirectory.first)
            .bind { _ in box.chunk("CMT2", .iso).mapFound(TIFFDirectory.first) }
            .flatMap { image, details in EXIF.tags(image: image, details: details) }
    }
}
