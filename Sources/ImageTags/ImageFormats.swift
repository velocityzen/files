import Bytes
import BytesReader
import FP

// Each image format stores the EXIF block in a different place. An image without a block is not
// damaged. It only has no tags.
extension TagFormat<ImageTags> {
    /// TIFF, and the raw formats that have the structure of TIFF.
    ///
    /// The whole file is one EXIF block. Most cameras write their raw files in this way.
    static let tiff = TagFormat(
        fileExtensions: ["tif", "tiff", "dng", "cr2", "nef", "arw", "pef", "orf", "rw2"],
        recognizes: { TIFFDirectory.order(of: $0) != nil },
        read: EXIF.tags(in:))

    /// JPEG, with the EXIF block in a segment before the pixels.
    static let jpeg = TagFormat(
        fileExtensions: ["jpg", "jpeg", "jpe"],
        recognizes: { $0.starts(with: [0xFF, 0xD8, 0xFF]) },
        read: { JPEG.exif(in: $0) |> tags })

    /// PNG, with the EXIF block in the `eXIf` chunk.
    static let png = TagFormat(
        fileExtensions: ["png"],
        recognizes: { $0.starts(with: pngSignature) },
        read: { $0.chunk(named: "eXIf", layout: .png, from: pngSignature.count) |> tags })

    /// WebP, with the EXIF block in the `EXIF` chunk of a RIFF file.
    static let webP = TagFormat(
        fileExtensions: ["webp"],
        recognizes: { $0.name(at: 0) == "RIFF" && $0.name(at: 8) == "WEBP" },
        read: { file in
            file.form().flatMap { form in form.chunk(named: "EXIF", layout: .riff) } |> tags
        })

    /// HEIC and AVIF. Both have the same structure, but they compress the pixels differently.
    static let heif = TagFormat(
        fileExtensions: ["heic", "heif", "hif", "avif"],
        recognizes: { start in
            guard start.name(at: 4) == "ftyp",
                let length = start.integer(UInt32.self, at: 0, order: .bigEndian)
            else {
                return false
            }
            // The main brand is at offset 8 and its version at offset 12. After them come the
            // other brands with which the file is compatible.
            return stride(from: 8, to: min(Int(length), start.byteCount), by: 4).contains {
                offset in
                offset != 12 && start.name(at: offset).map(heifBrands.contains) == true
            }
        },
        read: { HEIF.exif(in: $0) |> tags })

    /// The raw files of newer Canon cameras.
    static let cr3 = TagFormat(
        fileExtensions: ["cr3"],
        recognizes: { $0.name(at: 4) == "ftyp" && $0.name(at: 8) == "crx " },
        read: CR3.tags(in:))

    /// The raw files of Fujifilm cameras.
    ///
    /// They contain a JPEG preview with the EXIF block. The header says where the preview starts.
    static let raf = TagFormat(
        fileExtensions: ["raf"],
        recognizes: { $0.starts(with: Array("FUJIFILMCCD-RAW ".utf8)) },
        read: { file in
            file.integer(UInt32.self, at: 84, order: .bigEndian)
                .flatMap { start in file.section(from: Int(start)) }
                .flatMap(JPEG.exif) |> tags
        })

    private static let pngSignature: [UInt8] = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    ]

    /// The brands of still images, image collections and image sequences. A video has none of
    /// these.
    private static let heifBrands: Set<ChunkName> = [
        "mif1", "msf1", "heic", "heix", "heim", "heis", "hevc", "hevx", "avif", "avis",
    ]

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
