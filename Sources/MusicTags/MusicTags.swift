@_exported import enum MediaBytes.MediaTagsError
import MediaBytes

/// What a music file says about itself
public struct MusicTags: Sendable, Equatable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var albumArtist: String?
    public var track: Int?
    /// How many tracks the disc has: 12 of `3/12`
    public var trackTotal: Int?
    public var disc: Int?
    /// How many discs the album has
    public var discTotal: Int?
    public var year: Int?
    public var genre: String?
    public var composer: String?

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

    static let formats: [TagFormat<MusicTags>] = [
        .flac, .m4a, .ogg, .wav, .aiff, .ape, .wma, .mp3,
    ]

    /// The extensions of the files this reads, in lower case and without the dot
    public static let fileExtensions = MediaBytes.fileExtensions(of: formats)

    /// Reads the tags of the music file at `path`. A sound file without tags gives empty ones.
    public static func read(from path: String) -> Result<MusicTags, MediaTagsError> {
        readTags(at: path, in: formats)
    }
}
