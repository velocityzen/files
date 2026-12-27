/// The largest number of each tag in a group of files, such as the tracks of one album.
///
/// These numbers say how many digits a number needs in a path. They also say whether an album has
/// more than one disc.
struct BiggestNumbers: Sendable, Equatable {
    private(set) var track: Int?
    private(set) var disc: Int?
    private(set) var season: Int?
    private(set) var episode: Int?

    /// Creates the largest numbers from the tags of one file: its own numbers and its totals.
    init(_ tags: MediaTags) {
        switch tags {
            case .image: break
            case .music(let music):
                track = Self.bigger(music.track, music.trackTotal)
                disc = Self.bigger(music.disc, music.discTotal)
            case .video(let video):
                season = video.season
                episode = video.episode
        }
    }

    /// Returns the larger number of each tag from two groups of files.
    func merging(_ other: BiggestNumbers) -> BiggestNumbers {
        var merged = self
        merged.track = Self.bigger(track, other.track)
        merged.disc = Self.bigger(disc, other.disc)
        merged.season = Self.bigger(season, other.season)
        merged.episode = Self.bigger(episode, other.episode)
        return merged
    }

    /// Returns the larger of two numbers, or the only one if the other is `nil`.
    private static func bigger(_ first: Int?, _ second: Int?) -> Int? {
        guard let first, let second else {
            return first ?? second
        }
        return max(first, second)
    }
}

extension [MediaFile] {
    /// Returns the files with information about the other files of their album or show.
    ///
    /// Some patterns depend on more than one file. For example, `{track}` has three digits if the
    /// album has more than 99 tracks, and `{disc:gt(1)}` needs the number of discs. Call this
    /// function with all files before you call ``PathPattern/path(for:)`` for each of them:
    ///
    /// ```swift
    /// let paths = files.countedTogether().map { pattern.path(for: $0) }
    /// ```
    ///
    /// - Returns: The same files in the same order.
    public func countedTogether() -> [MediaFile] {
        let groups = map(\.group)
        let biggest = Dictionary(
            zip(groups, self).compactMap { group, file in group.map { ($0, file.biggest) } },
            uniquingKeysWith: { $0.merging($1) })
        return zip(groups, self).map { group, file in
            var counted = file
            counted.biggest = group.flatMap { biggest[$0] } ?? file.biggest
            return counted
        }
    }
}

extension MediaFile {
    /// The files that belong together.
    fileprivate enum Group: Hashable {
        /// An album with a known album artist.
        case album(String, by: String)
        /// An album without a known album artist.
        ///
        /// Many albums have the same title, such as `Greatest Hits`. The files must therefore also
        /// be in the same folder, or in folders side by side, such as one folder for each disc.
        case albumIn(folder: String, String)
        /// The episodes of a show.
        case show(String)
        /// The files of one folder, if their tags name no album and no show.
        case folder(String)
    }

    /// The group to which the file belongs, or `nil` for an image.
    fileprivate var group: Group? {
        switch tags {
            case .image: nil
            case .music(let music):
                if let album = music.album {
                    music.albumArtist.map { .album(album, by: $0) }
                        ?? .albumIn(folder: path.parentPath.parentPath, album)
                } else {
                    .folder(path.parentPath)
                }
            case .video(let video): video.show.map(Group.show) ?? .folder(path.parentPath)
        }
    }
}
