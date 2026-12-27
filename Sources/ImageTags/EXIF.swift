import Bytes
import BytesReader
import FP

/// Reads the tags in an EXIF block. The block has the structure of a TIFF file.
enum EXIF {
    // The numbers that EXIF gives to the values
    private static let make: UInt16 = 0x010F
    private static let model: UInt16 = 0x0110
    /// Points to a second directory, with the details of the photo.
    private static let details: UInt16 = 0x8769
    /// `DateTimeOriginal`, the date at which the photo was taken.
    private static let original: UInt16 = 0x9003
    /// `DateTimeDigitized`, the date at which the photo was scanned.
    private static let digitized: UInt16 = 0x9004
    private static let lens: UInt16 = 0xA434

    /// Reads the tags in an EXIF block.
    ///
    /// - Parameter block: The block, from the first byte of its TIFF header.
    static func tags(in block: ByteSection) -> Result<ImageTags, ByteReaderError> {
        TIFFDirectory.first(in: block)
            .bind { image in image.directory(details) }
            .flatMap { image, details in tags(image: image, details: details) }
    }

    /// Reads the tags in the two directories of an EXIF block.
    ///
    /// - Parameters:
    ///   - image: The directory that describes the image.
    ///   - details: The directory that describes how the photo was taken.
    static func tags(image: TIFFDirectory?, details: TIFFDirectory?) -> Result<
        ImageTags, ByteReaderError
    > {
        flatten(
            // Some raw files have the date in the directory of the image
            captureDate(in: [details, image].compact()), image?.text(make) ?? .success(nil),
            image?.text(model) ?? .success(nil), lens(in: details)
        )
        .map { date, make, model, lens in
            ImageTags(captureDate: date, cameraMake: make, cameraModel: model, lens: lens)
        }
    }

    /// Reads the model of the lens.
    ///
    /// Sony cameras write a row of dashes if they do not recognize the lens. The result is `nil`
    /// for such a text.
    private static func lens(in details: TIFFDirectory?) -> Result<String?, ByteReaderError> {
        (details?.text(lens) ?? .success(nil)).map { lens in
            lens.flatMap { $0.allSatisfy { $0 == "-" } ? nil : $0 }
        }
    }

    /// Reads the date at which the photo was taken, or else the date at which it was scanned.
    ///
    /// This ignores the third date of EXIF, `DateTime`, because image editors change it when they
    /// save the file.
    private static func captureDate(in directories: [TIFFDirectory]) -> Result<
        CaptureDate?, ByteReaderError
    > {
        [original, digitized]
            .flatMap { tag in directories.map { (tag, $0) } }
            .firstValue { tag, directory in
                directory.text(tag).map { $0.flatMap(CaptureDate.init) }
            }
    }
}
