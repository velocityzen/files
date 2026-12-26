/// What a pattern can say about a file, by its name in the pattern. The names are the ones
/// that Plays uses for its title pattern.
public enum PathTag: String, CaseIterable, Sendable {
    /// The file's name without its extension
    case file
    case modifiedYear = "modified_year"
    case modifiedMonth = "modified_month"
    case modifiedDay = "modified_day"
    case title
    case artist
    case album
    case albumArtist = "album_artist"
    case track
    case disc
    case genre
    case composer
    case show
    case season
    case episode
    case year
    case month
    case day
    case hour
    case minute
    case second
    case make
    case camera
    case lens

    /// The tags that files of a kind can have
    public static func tags(of kind: MediaKind) -> [PathTag] {
        switch kind {
            case .image: date + [.make, .camera, .lens] + ofEveryFile
            case .music:
                [
                    .title, .artist, .album, .albumArtist, .track, .disc, .year, .genre, .composer,
                ] + ofEveryFile
            case .video:
                [.title, .show, .season, .episode] + date + [.make, .camera] + ofEveryFile
        }
    }

    /// When the photo or the video was taken
    private static let date: [PathTag] = [.year, .month, .day, .hour, .minute, .second]
    /// The ones that every file has, whatever its tags say
    public static let ofEveryFile: [PathTag] = [.file, .modifiedYear, .modifiedMonth, .modifiedDay]
}
