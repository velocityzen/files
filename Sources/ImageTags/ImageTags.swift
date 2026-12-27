@_exported import struct BytesReader.CaptureDate
@_exported import enum BytesReader.MediaTagsError
import BytesReader

/// The tags of an image file, such as the date of the photo and the name of the camera.
///
/// Use ``read(from:)`` to read the tags of a file. A tag that the file does not have is `nil`.
///
/// ```swift
/// switch ImageTags.read(from: "IMG_0001.HEIC") {
///     case .success(let tags):
///         print(tags.cameraModel ?? "The camera is not known")
///     case .failure(let error):
///         print("IMG_0001.HEIC: \(error.localizedDescription)")
/// }
/// ```
///
/// The library reads the EXIF data of JPEG, HEIC, AVIF, PNG, WebP and TIFF files, and of the raw
/// files of most cameras. It reads only the parts of a file that contain tags, so it is also fast
/// for large files.
public struct ImageTags: Sendable, Equatable {
    /// The date and time at which the photo was taken.
    ///
    /// If the file does not have this date, the value is the date at which the photo was scanned.
    public var captureDate: CaptureDate?
    /// The name of the company that made the camera, such as `Canon`.
    public var cameraMake: String?
    /// The model of the camera, such as `Canon EOS R5`.
    public var cameraModel: String?
    /// The model of the lens, such as `RF24-70mm F2.8 L IS USM`.
    public var lens: String?

    /// Creates image tags from known values. Each tag is `nil` by default.
    ///
    /// - Parameters:
    ///   - captureDate: The date and time at which the photo was taken.
    ///   - cameraMake: The name of the company that made the camera.
    ///   - cameraModel: The model of the camera.
    ///   - lens: The model of the lens.
    public init(
        captureDate: CaptureDate? = nil, cameraMake: String? = nil, cameraModel: String? = nil,
        lens: String? = nil
    ) {
        self.captureDate = captureDate
        self.cameraMake = cameraMake
        self.cameraModel = cameraModel
        self.lens = lens
    }

    /// The formats that the library reads. The first one that recognizes a file reads it.
    static let formats: [TagFormat<ImageTags>] = [
        .jpeg, .heif, .png, .webP, .tiff, .cr3, .raf,
    ]

    /// The usual extensions of the supported files, in lowercase and without the dot.
    ///
    /// Use this set to find the files that are of interest, for example in a folder. The library
    /// itself uses the content of a file to find its format, not the extension.
    public static let fileExtensions = BytesReader.fileExtensions(of: formats)

    /// Reads the tags of an image file.
    ///
    /// If the image has no tags, the result is a success in which each tag is `nil`.
    ///
    /// - Parameter path: The path of the file.
    /// - Returns: The tags, or an error if the file cannot be read, is damaged, or is not in a
    ///   supported format.
    public static func read(from path: String) -> Result<ImageTags, MediaTagsError> {
        readTags(at: path, in: formats)
    }
}
