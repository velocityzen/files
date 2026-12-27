@_exported import struct BytesReader.CaptureDate
@_exported import enum BytesReader.MediaTagsError
import BytesReader

/// The tags of a video file, such as the title of a film or the date of a recording.
///
/// Use ``read(from:)`` to read the tags of a file. A tag that the file does not have is `nil`.
///
/// ```swift
/// switch VideoTags.read(from: "S01E02.mkv") {
///     case .success(let tags):
///         print(tags.show ?? "The show is not known", tags.episode ?? 0)
///     case .failure(let error):
///         print("S01E02.mkv: \(error.localizedDescription)")
/// }
/// ```
///
/// The library reads MP4, M4V, MOV, MKV, WebM and AVI files. It never reads the video itself, so it
/// is also fast for large files.
public struct VideoTags: Sendable, Equatable {
    /// The title of the film, the episode or the recording.
    public var title: String?
    /// The name of the show to which an episode belongs.
    public var show: String?
    /// The number of the season to which an episode belongs.
    public var season: Int?
    /// The number of the episode in its season.
    public var episode: Int?
    /// The date and time at which the video was recorded.
    ///
    /// If the file has only the date at which it was created, the value is that date. Most programs
    /// write it in UTC.
    public var captureDate: CaptureDate?
    /// The name of the company that made the camera, such as `Apple`.
    public var cameraMake: String?
    /// The model of the camera, such as `iPhone 15 Pro`.
    public var cameraModel: String?

    /// Creates video tags from known values. Each tag is `nil` by default.
    ///
    /// - Parameters:
    ///   - title: The title of the film, the episode or the recording.
    ///   - show: The name of the show.
    ///   - season: The number of the season.
    ///   - episode: The number of the episode in its season.
    ///   - captureDate: The date and time at which the video was recorded.
    ///   - cameraMake: The name of the company that made the camera.
    ///   - cameraModel: The model of the camera.
    public init(
        title: String? = nil, show: String? = nil, season: Int? = nil, episode: Int? = nil,
        captureDate: CaptureDate? = nil, cameraMake: String? = nil, cameraModel: String? = nil
    ) {
        self.title = title
        self.show = show
        self.season = season
        self.episode = episode
        self.captureDate = captureDate
        self.cameraMake = cameraMake
        self.cameraModel = cameraModel
    }

    /// The formats that the library reads. The first one that recognizes a file reads it.
    static let formats: [TagFormat<VideoTags>] = [.mp4, .matroska, .avi]

    /// The usual extensions of the supported files, in lowercase and without the dot.
    ///
    /// Use this set to find the files that are of interest, for example in a folder. The library
    /// itself uses the content of a file to find its format, not the extension.
    public static let fileExtensions = BytesReader.fileExtensions(of: formats)

    /// Reads the tags of a video file.
    ///
    /// If the video has no tags, the result is a success in which each tag is `nil`.
    ///
    /// - Parameter path: The path of the file.
    /// - Returns: The tags, or an error if the file cannot be read, is damaged, or is not in a
    ///   supported format.
    public static func read(from path: String) -> Result<VideoTags, MediaTagsError> {
        readTags(at: path, in: formats)
    }
}
