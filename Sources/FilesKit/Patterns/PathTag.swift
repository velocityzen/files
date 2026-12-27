/// A tag that a ``PathPattern`` can contain.
///
/// The raw value is the name of the tag in a pattern. For example, ``albumArtist`` is
/// `{album_artist}`. Use ``tags(of:)`` to find the tags of one kind of file.
public enum PathTag: String, CaseIterable, Sendable {
    // The names are the same as in the title pattern of the app Plays

    /// The name of the file without its extension.
    case file
    /// The year in which the file was last changed, in UTC.
    case modifiedYear = "modified_year"
    /// The month in which the file was last changed, in UTC.
    case modifiedMonth = "modified_month"
    /// The day of the month on which the file was last changed, in UTC.
    case modifiedDay = "modified_day"
    /// The title of a track, a film or an episode.
    case title
    /// The artist of a track.
    case artist
    /// The title of an album.
    case album
    /// The artist of a whole album.
    case albumArtist = "album_artist"
    /// The number of a track on its disc.
    case track
    /// The number of a disc in its album.
    case disc
    /// The genre of a track.
    case genre
    /// The composer of a track.
    case composer
    /// The name of a show.
    case show
    /// The number of a season.
    case season
    /// The number of an episode in its season.
    case episode
    /// The year of a track, or the year in which a photo or a video was taken.
    case year
    /// The month in which a photo or a video was taken.
    case month
    /// The day of the month on which a photo or a video was taken.
    case day
    /// The hour at which a photo or a video was taken, from 00 to 23.
    case hour
    /// The minute at which a photo or a video was taken.
    case minute
    /// The second at which a photo or a video was taken.
    case second
    /// The name of the company that made the camera.
    case make
    /// The model of the camera.
    case camera
    /// The model of the lens.
    case lens

    /// Returns the tags that files of a kind can have.
    ///
    /// The list includes ``commonTags``, which come last.
    public static func tags(of kind: MediaKind) -> [PathTag] {
        switch kind {
            case .image: date + [.make, .camera, .lens] + commonTags
            case .music:
                [
                    .title, .artist, .album, .albumArtist, .track, .disc, .year, .genre, .composer,
                ] + commonTags
            case .video:
                [.title, .show, .season, .episode] + date + [.make, .camera] + commonTags
        }
    }

    /// The parts of the date at which a photo or a video was taken.
    private static let date: [PathTag] = [.year, .month, .day, .hour, .minute, .second]
    /// The tags that files of all kinds have.
    ///
    /// Their values come from the name and the modification date of a file, not from its content.
    public static let commonTags: [PathTag] = [.file, .modifiedYear, .modifiedMonth, .modifiedDay]
}
