import Foundation
import MediaBytes

/// Each image format keeps the EXIF block in a place of its own. An image without one is
/// sound, and has no tags.
extension TagFormat<ImageTags> {
    /// The file is the block
    static let tiff = TagFormat(
        fileExtensions: ["tif", "tiff"],
        recognizes: { TIFFDirectory.order(of: $0) != nil },
        read: EXIF.tags(in:))

    static let jpeg = TagFormat(
        fileExtensions: ["jpg", "jpeg", "jpe"],
        recognizes: { $0.starts(with: [0xFF, 0xD8, 0xFF]) },
        read: { tags(in: JPEG.exif(in: $0)) })

    static let png = TagFormat(
        fileExtensions: ["png"],
        recognizes: { $0.starts(with: pngSignature) },
        read: { tags(in: $0.chunk("eXIf", .png, from: pngSignature.count)) })

    static let webP = TagFormat(
        fileExtensions: ["webp"],
        recognizes: { $0.name(at: 0) == "RIFF" && $0.name(at: 8) == "WEBP" },
        read: { file in
            tags(
                in: file.chunk("RIFF", .riff).flatMap { riff in
                    // "WEBP" comes before the first chunk
                    riff?.chunk("EXIF", .riff, from: 4) ?? .failure(.damaged)
                })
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
        read: { tags(in: HEIF.exif(in: $0)) })

    private static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    /// Those of image collections, still images and sequences. A video has none of them.
    private static let heifBrands: Set<String> = [
        "mif1", "msf1", "heic", "heix", "heim", "heis", "hevc", "hevx", "avif", "avis",
    ]

    /// The tags of the block that was found, if there is one
    private static func tags(in block: Result<ByteSection?, MediaTagsError>) -> Result<
        ImageTags, MediaTagsError
    > {
        block.flatMap { block in
            block.map(withoutLabel) ?? .success(nil)
        }
        .flatMap { block in
            block.map(EXIF.tags(in:)) ?? .success(ImageTags())
        }
    }

    /// The block after the label `Exif`, which JPEG needs before it and some programs write in
    /// the other formats too
    private static func withoutLabel(_ block: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        block.read(at: 0, upTo: 6).flatMap { start in
            block.section(from: start.starts(with: JPEG.exifLabel) ? 6 : 0).map(Optional.some)
        }
    }
}

enum JPEG {
    /// Two zeros follow, but not every program writes the second one as a zero
    static let exifLabel = Data("Exif\0".utf8)

    /// The content of the first segment that holds EXIF, or nil if the pixels start before one
    static func exif(in file: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        var offset = 2
        while true {
            switch file.read(at: offset, upTo: 10) {
                case .failure(let error): return .failure(error)
                case .success(let header):
                    guard header.first == 0xFF,
                        let marker = header.integer(UInt8.self, at: 1, .big)
                    else {
                        return .failure(.damaged)
                    }
                    switch marker {
                        // A marker can have any number of these before it
                        case 0xFF: offset += 1
                        // Markers without content
                        case 0x01, 0xD0...0xD8: offset += 2
                        // The pixels, and the end
                        case 0xDA, 0xD9: return .success(nil)
                        default:
                            // The length counts its own two bytes
                            guard let length = header.integer(UInt16.self, at: 2, .big), length >= 2
                            else {
                                return .failure(.damaged)
                            }
                            if marker == 0xE1, header.dropFirst(4).starts(with: exifLabel) {
                                return file.section(at: offset + 4, count: Int(length) - 2)
                                    .map(Optional.some)
                            }
                            offset += 2 + Int(length)
                    }
            }
        }
    }
}
