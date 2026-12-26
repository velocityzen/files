/// The biggest number of each tag among files that belong together. It says how many digits a
/// number needs, and whether an album has more than one disc.
struct BiggestNumbers: Sendable, Equatable {
    private(set) var track: Int?
    private(set) var disc: Int?
    private(set) var season: Int?
    private(set) var episode: Int?

    /// What one file knows: its own numbers, and the totals that its tags have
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

    func merging(_ other: BiggestNumbers) -> BiggestNumbers {
        var merged = self
        merged.track = Self.bigger(track, other.track)
        merged.disc = Self.bigger(disc, other.disc)
        merged.season = Self.bigger(season, other.season)
        merged.episode = Self.bigger(episode, other.episode)
        return merged
    }

    private static func bigger(_ first: Int?, _ second: Int?) -> Int? {
        guard let first, let second else {
            return first ?? second
        }
        return max(first, second)
    }
}

extension [MediaFile] {
    /// The files, each with the biggest numbers of its album or its show in all of them. Every
    /// file of an album then gets as many digits as the others, and a disc where they have one.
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
    /// What makes files belong together
    fileprivate enum Group: Hashable {
        case album(String, by: String)
        /// An album whose files do not say who it is by. Many albums have a name such as
        /// `Greatest Hits`, so its files are in one folder too, or in folders beside each other,
        /// such as one for each disc.
        case albumIn(folder: String, String)
        case show(String)
        /// For files that name neither
        case folder(String)
    }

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
