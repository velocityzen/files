@_exported import enum BytesReader.MediaTagsError
import BytesReader

/// The tags of a music file, such as the title and the artist.
///
/// Use ``read(from:)`` to read the tags of a file. A tag that the file does not have is `nil`.
///
/// ```swift
/// switch MusicTags.read(from: "01.flac") {
///     case .success(let tags):
///         print(tags.artist ?? "Unknown artist", tags.title ?? "Unknown title")
///     case .failure(let error):
///         print("01.flac: \(error.localizedDescription)")
/// }
/// ```
///
/// The library reads MP3, M4A, FLAC, Ogg, Opus, WAV, AIFF, WMA, Monkey's Audio and WavPack files.
/// It understands the tag systems of all these formats and gives the same properties for each. It
/// reads only the parts of a file that contain tags, so it is also fast for large files.
public struct MusicTags: Sendable, Equatable {
    /// The title of the track.
    public var title: String?
    /// The artist of the track.
    public var artist: String?
    /// The title of the album.
    public var album: String?
    /// The artist of the whole album.
    ///
    /// This is different from ``artist`` if the tracks of the album have different artists.
    public var albumArtist: String?
    /// The number of the track on its disc.
    public var track: Int?
    /// The number of tracks on the disc. For example, a file can store the track as `3/12`, and
    /// then this value is 12.
    public var trackTotal: Int?
    /// The number of the disc in the album.
    public var disc: Int?
    /// The number of discs in the album.
    public var discTotal: Int?
    /// The year of the recording, or of the release if the file has only that.
    public var year: Int?
    /// The name of the genre, such as `Jazz`. A genre that a file stores as a number also has its
    /// name here.
    public var genre: String?
    /// The composer of the music.
    public var composer: String?

    /// Creates music tags from known values. Each tag is `nil` by default.
    ///
    /// - Parameters:
    ///   - title: The title of the track.
    ///   - artist: The artist of the track.
    ///   - album: The title of the album.
    ///   - albumArtist: The artist of the whole album.
    ///   - track: The number of the track on its disc.
    ///   - trackTotal: The number of tracks on the disc.
    ///   - disc: The number of the disc in the album.
    ///   - discTotal: The number of discs in the album.
    ///   - year: The year of the recording or the release.
    ///   - genre: The name of the genre.
    ///   - composer: The composer of the music.
    public init(
        title: String? = nil, artist: String? = nil, album: String? = nil,
        albumArtist: String? = nil, track: Int? = nil, trackTotal: Int? = nil, disc: Int? = nil,
        discTotal: Int? = nil, year: Int? = nil, genre: String? = nil, composer: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.track = track
        self.trackTotal = trackTotal
        self.disc = disc
        self.discTotal = discTotal
        self.year = year
        self.genre = genre
        self.composer = composer
    }

    /// The formats that the library reads. The first one that recognizes a file reads it.
    static let formats: [TagFormat<MusicTags>] = [
        .flac, .m4a, .ogg, .wav, .aiff, .ape, .wma, .mp3,
    ]

    /// The usual extensions of the supported files, in lowercase and without the dot.
    ///
    /// Use this set to find the files that are of interest, for example in a folder. The library
    /// itself uses the content of a file to find its format, not the extension.
    public static let fileExtensions = BytesReader.fileExtensions(of: formats)

    /// Reads the tags of a music file.
    ///
    /// If the file has no tags, the result is a success in which each tag is `nil`.
    ///
    /// - Parameter path: The path of the file.
    /// - Returns: The tags, or an error if the file cannot be read, is damaged, or is not in a
    ///   supported format.
    public static func read(from path: String) -> Result<MusicTags, MediaTagsError> {
        readTags(at: path, in: formats)
    }
}
