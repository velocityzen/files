import Foundation
import ImageTags
import MusicTags
import VideoTags

/// The tags of a file of any kind
public enum MediaTags: Sendable, Equatable {
    case image(ImageTags)
    case music(MusicTags)
    case video(VideoTags)

    /// Reads the tags of the file at `path`
    public static func read(_ kind: MediaKind, from path: String) -> Result<
        MediaTags, MediaTagsError
    > {
        switch kind {
            case .image: ImageTags.read(from: path).map(MediaTags.image)
            case .music: MusicTags.read(from: path).map(MediaTags.music)
            case .video: VideoTags.read(from: path).map(MediaTags.video)
        }
    }

    /// The tags of a file that has none
    static func none(of kind: MediaKind) -> MediaTags {
        switch kind {
            case .image: .image(ImageTags())
            case .music: .music(MusicTags())
            case .video: .video(VideoTags())
        }
    }
}

/// Everything about a file that a pattern can put in its new path
public struct MediaFile: Sendable, Equatable {
    /// With its extension, without its folder
    public let name: String
    public let modified: Date?
    public let tags: MediaTags

    public init(name: String, modified: Date?, tags: MediaTags) {
        self.name = name
        self.modified = modified
        self.tags = tags
    }

    /// What the file has for a tag, or nil if it has no value for it
    func value(_ tag: PathTag) -> TagValue? {
        switch tag {
            case .file: .text(String(FileName.split(name).stem))
            case .modifiedYear: modifiedDay.map { .number($0.year, digits: 4) }
            case .modifiedMonth: modifiedDay.map { .number($0.month) }
            case .modifiedDay: modifiedDay.map { .number($0.day) }
            default:
                switch tags {
                    case .image(let image): Self.value(tag, of: image)
                    case .music(let music): Self.value(tag, of: music)
                    case .video(let video): Self.value(tag, of: video)
                }
        }
    }

    private static func value(_ tag: PathTag, of image: ImageTags) -> TagValue? {
        switch tag {
            case .make: image.make.map(TagValue.text)
            case .camera: image.camera.map(TagValue.text)
            case .lens: image.lens.map(TagValue.text)
            default: image.captured.flatMap { part(tag, of: $0) }
        }
    }

    private static func value(_ tag: PathTag, of music: MusicTags) -> TagValue? {
        switch tag {
            case .title: music.title.map(TagValue.text)
            case .artist: music.artist.map(TagValue.text)
            case .album: music.album.map(TagValue.text)
            case .albumArtist: music.albumArtist.map(TagValue.text)
            case .track: music.track.map { .number($0, total: music.trackTotal) }
            case .disc: music.disc.map { .number($0, digits: 1, total: music.discTotal) }
            case .year: music.year.map { .number($0, digits: 4) }
            case .genre: music.genre.map(TagValue.text)
            case .composer: music.composer.map(TagValue.text)
            default: nil
        }
    }

    private static func value(_ tag: PathTag, of video: VideoTags) -> TagValue? {
        switch tag {
            case .title: video.title.map(TagValue.text)
            case .show: video.show.map(TagValue.text)
            case .season: video.season.map { .number($0) }
            case .episode: video.episode.map { .number($0) }
            case .make: video.make.map(TagValue.text)
            case .camera: video.camera.map(TagValue.text)
            default: video.captured.flatMap { part(tag, of: $0) }
        }
    }

    private static func part(_ tag: PathTag, of date: CaptureDate) -> TagValue? {
        switch tag {
            case .year: .number(date.year, digits: 4)
            case .month: .number(date.month)
            case .day: .number(date.day)
            case .hour: .number(date.hour)
            case .minute: .number(date.minute)
            case .second: .number(date.second)
            default: nil
        }
    }

    /// The day the file was last changed, in UTC. In local time, a file could get another path
    /// after the computer moved to another time zone.
    private var modifiedDay: (year: Int, month: Int, day: Int)? {
        modified.flatMap { modified in
            let parts = Self.utc.dateComponents([.year, .month, .day], from: modified)
            guard let year = parts.year, let month = parts.month, let day = parts.day else {
                return nil
            }
            return (year, month, day)
        }
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}
