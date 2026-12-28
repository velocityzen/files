import Bytes
import BytesReader
import FP
import FileType

// Each image format stores the EXIF block in a different place. An image without a block is not
// damaged. It only has no tags.
extension TagFormat<ImageTags> {
    /// TIFF, and the raw formats that have the structure of TIFF.
    ///
    /// The whole file is one EXIF block. Most cameras write their raw files in this way.
    static let tiff = TagFormat(
        types: [.tif, .dng, .cr2, .nef, .arw, .orf, .rw2],
        fileExtensions: ["tif", "tiff", "dng", "cr2", "nef", "arw", "pef", "orf", "rw2"],
        read: EXIF.tags(in:))

    /// JPEG, with the EXIF block in a segment before the pixels.
    static let jpeg = TagFormat(
        types: [.jpg, .jls],
        fileExtensions: ["jpg", "jpeg", "jpe"],
        read: { JPEG.exif(in: $0) |> tags })

    /// PNG, with the EXIF block in the `eXIf` chunk.
    static let png = TagFormat(
        types: [.png, .apng],
        fileExtensions: ["png"],
        // The chunks come after the signature of 8 bytes
        read: { $0.chunk(named: "eXIf", layout: .png, from: 8) |> tags })

    /// WebP, with the EXIF block in the `EXIF` chunk of a RIFF file.
    static let webP = TagFormat(
        types: [.webp],
        fileExtensions: ["webp"],
        read: { file in
            file.form().flatMap { form in form.chunk(named: "EXIF", layout: .riff) } |> tags
        })

    /// HEIC and AVIF. Both have the same structure, but they compress the pixels differently.
    static let heif = TagFormat(
        types: [.heic, .avif],
        fileExtensions: ["heic", "heif", "hif", "avif"],
        read: { HEIF.exif(in: $0) |> tags })

    /// The raw files of newer Canon cameras.
    static let cr3 = TagFormat(
        types: [.cr3],
        fileExtensions: ["cr3"],
        read: CR3.tags(in:))

    /// The raw files of Fujifilm cameras.
    ///
    /// They contain a JPEG preview with the EXIF block. The header says where the preview starts.
    static let raf = TagFormat(
        types: [.raf],
        fileExtensions: ["raf"],
        read: { file in
            file.integer(UInt32.self, at: 84, order: .bigEndian)
                .flatMap { start in file.section(from: Int(start)) }
                .flatMap(JPEG.exif) |> tags
        })

    /// Reads the tags in the EXIF block that a search found, or returns no tags if it found none.
    private static func tags(_ block: Result<ByteSection?, ByteReaderError>) -> Result<
        ImageTags, ByteReaderError
    > {
        block.mapFound(withoutLabel)
            .mapFound(EXIF.tags(in:))
            .map { $0 ?? ImageTags() }
    }

    /// Returns the EXIF block without the label `Exif` before it.
    ///
    /// Only JPEG files need this label, but some programs also write it in other formats.
    private static func withoutLabel(_ block: ByteSection) -> Result<ByteSection, ByteReaderError> {
        block.decode(at: 0, upTo: 6) { start in start.starts(with: JPEG.exifLabel) ? 6 : 0 }
            .flatMap { start in block.section(from: start) }
    }
}
