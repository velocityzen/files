import FP
import Foundation
import MediaBytes

/// Each image format keeps the EXIF block in a place of its own. An image without one is
/// sound, and has no tags.
extension TagFormat<ImageTags> {
    /// The file is the block. Most cameras write their raw files so.
    static let tiff = TagFormat(
        fileExtensions: ["tif", "tiff", "dng", "cr2", "nef", "arw", "pef", "orf", "rw2"],
        recognizes: { TIFFDirectory.order(of: $0) != nil },
        read: EXIF.tags(in:))

    static let jpeg = TagFormat(
        fileExtensions: ["jpg", "jpeg", "jpe"],
        recognizes: { $0.starts(with: [0xFF, 0xD8, 0xFF]) },
        read: { JPEG.exif(in: $0) |> tags })

    static let png = TagFormat(
        fileExtensions: ["png"],
        recognizes: { $0.starts(with: pngSignature) },
        read: { $0.chunk("eXIf", .png, from: pngSignature.count) |> tags })

    static let webP = TagFormat(
        fileExtensions: ["webp"],
        recognizes: { $0.name(at: 0) == "RIFF" && $0.name(at: 8) == "WEBP" },
        read: { file in
            file.form().flatMap { form in form.chunk("EXIF", .riff) } |> tags
        })

    /// HEIC and AVIF, which differ in how they compress the pixels
    static let heif = TagFormat(
        fileExtensions: ["heic", "heif", "hif", "avif"],
        recognizes: { start in
            guard start.name(at: 4) == "ftyp", let length = start.integer(UInt32.self, at: 0, .big)
            else {
                return false
            }
            // The main brand, then after its version the brands the file is compatible with
            return stride(from: 8, to: min(Int(length), start.count), by: 4).contains { offset in
                offset != 12 && start.name(at: offset).map(heifBrands.contains) == true
            }
        },
        read: { HEIF.exif(in: $0) |> tags })

    static let cr3 = TagFormat(
        fileExtensions: ["cr3"],
        recognizes: { $0.name(at: 4) == "ftyp" && $0.name(at: 8) == "crx " },
        read: CR3.tags(in:))

    /// The raw files of Fujifilm. They hold a JPEG image of the photo, and the header says
    /// where it starts.
    static let raf = TagFormat(
        fileExtensions: ["raf"],
        recognizes: { $0.starts(with: Data("FUJIFILMCCD-RAW ".utf8)) },
        read: { file in
            file.integer(UInt32.self, at: 84, .big)
                .flatMap { start in file.section(from: Int(start)) }
                .flatMap(JPEG.exif) |> tags
        })

    private static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    /// Those of image collections, still images and sequences. A video has none of them.
    private static let heifBrands: Set<String> = [
        "mif1", "msf1", "heic", "heix", "heim", "heis", "hevc", "hevx", "avif", "avis",
    ]

    /// The tags of the block that was found, if there is one
    private static func tags(_ block: Result<ByteSection?, MediaTagsError>) -> Result<
        ImageTags, MediaTagsError
    > {
        block.mapFound(withoutLabel)
            .mapFound(EXIF.tags(in:))
            .map { $0 ?? ImageTags() }
    }

    /// The block after the label `Exif`, which JPEG needs before it and some programs write in
    /// the other formats too
    private static func withoutLabel(_ block: ByteSection) -> Result<ByteSection, MediaTagsError> {
        block.read(at: 0, upTo: 6)
            .flatMap { start in block.section(from: start.starts(with: JPEG.exifLabel) ? 6 : 0) }
    }
}
