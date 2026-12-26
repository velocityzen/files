@_exported import struct MediaBytes.CaptureDate
@_exported import enum MediaBytes.MediaTagsError
import MediaBytes

/// What an image file says about itself
public struct ImageTags: Sendable, Equatable {
    public var captured: CaptureDate?
    /// Who made the camera
    public var make: String?
    /// The camera's model
    public var camera: String?
    public var lens: String?

    public init(
        captured: CaptureDate? = nil, make: String? = nil, camera: String? = nil,
        lens: String? = nil
    ) {
        self.captured = captured
        self.make = make
        self.camera = camera
        self.lens = lens
    }

    static let formats: [TagFormat<ImageTags>] = [
        .jpeg, .heif, .png, .webP, .tiff, .cr3, .raf,
    ]

    /// The extensions of the files this reads, in lower case and without the dot
    public static let fileExtensions = MediaBytes.fileExtensions(of: formats)

    /// Reads the tags of the image at `path`. A sound image without tags gives empty ones.
    public static func read(from path: String) -> Result<ImageTags, MediaTagsError> {
        readTags(at: path, in: formats)
    }
}
