import Foundation

/// The tags to write to a track that is cut from an album.
///
/// The values come from a ``CueSheet``. Values such as the date are text, because a cue sheet can
/// contain any text there.
public struct AudioTags: Sendable, Equatable {
    /// The title of the track.
    public var title: String?
    /// The artist of the track.
    public var artist: String?
    /// The title of the album.
    public var album: String?
    /// The artist of the whole album.
    public var albumArtist: String?
    /// The composer of the music.
    public var composer: String?
    /// The genre of the album.
    public var genre: String?
    /// The date of the album, which is usually a year.
    public var date: String?
    /// The International Standard Recording Code, which identifies the recording.
    public var isrc: String?
    /// The number of the track.
    public var trackNumber: Int?
    /// The number of tracks in the cue sheet.
    public var trackTotal: Int?
    /// The number of the disc in the album.
    public var discNumber: String?
    /// The number of discs in the album.
    public var discTotal: String?

    /// Creates tags from known values. Each tag is `nil` by default.
    ///
    /// - Parameters:
    ///   - title: The title of the track.
    ///   - artist: The artist of the track.
    ///   - album: The title of the album.
    ///   - albumArtist: The artist of the whole album.
    ///   - composer: The composer of the music.
    ///   - genre: The genre of the album.
    ///   - date: The date of the album.
    ///   - isrc: The International Standard Recording Code.
    ///   - trackNumber: The number of the track.
    ///   - trackTotal: The number of tracks in the cue sheet.
    ///   - discNumber: The number of the disc in the album.
    ///   - discTotal: The number of discs in the album.
    public init(
        title: String? = nil, artist: String? = nil, album: String? = nil,
        albumArtist: String? = nil, composer: String? = nil, genre: String? = nil,
        date: String? = nil, isrc: String? = nil, trackNumber: Int? = nil,
        trackTotal: Int? = nil, discNumber: String? = nil, discTotal: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.composer = composer
        self.genre = genre
        self.date = date
        self.isrc = isrc
        self.trackNumber = trackNumber
        self.trackTotal = trackTotal
        self.discNumber = discNumber
        self.discTotal = discTotal
    }

    /// The tags as Vorbis comments, which is the form that FLAC files use.
    ///
    /// The order is always the same. Tags that are `nil` or empty are not in the array.
    public var vorbisComments: [(key: String, value: String)] {
        let fields: [(String, String?)] = [
            ("TITLE", title),
            ("ARTIST", artist),
            ("ALBUM", album),
            ("ALBUMARTIST", albumArtist),
            ("COMPOSER", composer),
            ("GENRE", genre),
            ("DATE", date),
            ("ISRC", isrc),
            ("TRACKNUMBER", trackNumber.map(String.init)),
            ("TRACKTOTAL", trackTotal.map(String.init)),
            ("DISCNUMBER", discNumber),
            ("DISCTOTAL", discTotal),
        ]
        return fields.compactMap { key, value in
            value.flatMap { $0.isEmpty ? nil : (key, $0) }
        }
    }
}
