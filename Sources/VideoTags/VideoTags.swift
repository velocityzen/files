@_exported import struct MediaBytes.CaptureDate
@_exported import enum MediaBytes.MediaTagsError
import MediaBytes

/// What a video file says about itself
public struct VideoTags: Sendable, Equatable {
    public var title: String?
    public var show: String?
    public var season: Int?
    public var episode: Int?
    public var captured: CaptureDate?
    /// Who made the camera
    public var make: String?
    /// The camera's model
    public var camera: String?

    public init(
        title: String? = nil, show: String? = nil, season: Int? = nil, episode: Int? = nil,
        captured: CaptureDate? = nil, make: String? = nil, camera: String? = nil
    ) {
        self.title = title
        self.show = show
        self.season = season
        self.episode = episode
        self.captured = captured
        self.make = make
        self.camera = camera
    }

    static let formats: [TagFormat<VideoTags>] = [.mp4, .matroska, .avi]

    /// The extensions of the files this reads, in lower case and without the dot
    public static let fileExtensions = MediaBytes.fileExtensions(of: formats)

    /// Reads the tags of the video at `path`. A sound video without tags gives empty ones.
    public static func read(from path: String) -> Result<VideoTags, MediaTagsError> {
        readTags(at: path, in: formats)
    }
}
