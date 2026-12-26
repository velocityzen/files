import FP
import MediaBytes

/// The tags of an EXIF block, which has the structure of a TIFF file
enum EXIF {
    private static let make: UInt16 = 0x010F
    private static let model: UInt16 = 0x0110
    private static let details: UInt16 = 0x8769
    private static let original: UInt16 = 0x9003
    private static let digitized: UInt16 = 0x9004
    private static let lens: UInt16 = 0xA434

    static func tags(in block: ByteSection) -> Result<ImageTags, MediaTagsError> {
        TIFFDirectory.first(in: block)
            .bind { image in image.directory(details) }
            .flatMap { image, details in tags(image: image, details: details) }
    }

    /// The tags in the directory of the image and in the one with the details of the photo
    static func tags(image: TIFFDirectory?, details: TIFFDirectory?) -> Result<
        ImageTags, MediaTagsError
    > {
        flatten(
            // Some raw files have the date beside the camera's name
            captured(in: [details, image].compact()), image?.text(make) ?? .success(nil),
            image?.text(model) ?? .success(nil), lens(in: details)
        )
        .map { captured, make, camera, lens in
            ImageTags(captured: captured, make: make, camera: camera, lens: lens)
        }
    }

    /// Sony cameras write dashes if the lens does not say what it is
    private static func lens(in details: TIFFDirectory?) -> Result<String?, MediaTagsError> {
        (details?.text(lens) ?? .success(nil)).map { lens in
            lens.flatMap { $0.allSatisfy { $0 == "-" } ? nil : $0 }
        }
    }

    /// When the photo was taken, or else when it was scanned. `DateTime` is left out, because
    /// editors change it when they save.
    private static func captured(in directories: [TIFFDirectory]) -> Result<
        CaptureDate?, MediaTagsError
    > {
        [original, digitized]
            .flatMap { tag in directories.map { (tag, $0) } }
            .firstValue { tag, directory in
                directory.text(tag).map { $0.flatMap(CaptureDate.init) }
            }
    }
}
