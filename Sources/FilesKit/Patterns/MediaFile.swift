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

    /// The text for a tag, or nil if the file has no value for it
    func value(_ tag: PathTag) -> String? {
        switch tag {
            case .file: (name as NSString).deletingPathExtension
            case .modifiedYear: modifiedDay.map { Self.number($0.year, digits: 4) }
            case .modifiedMonth: modifiedDay.map { Self.number($0.month) }
            case .modifiedDay: modifiedDay.map { Self.number($0.day) }
            default: tagValue(tag)
        }
    }

    private func tagValue(_ tag: PathTag) -> String? {
        switch tags {
            case .image(let image):
                switch tag {
                    case .make: image.make
                    case .camera: image.camera
                    case .lens: image.lens
                    default: image.captured.flatMap { Self.part(tag, of: $0) }
                }
            case .music(let music):
                switch tag {
                    case .title: music.title
                    case .artist: music.artist
                    case .album: music.album
                    case .albumArtist: music.albumArtist
                    case .track: music.track.map { Self.number($0) }
                    case .disc: music.disc.map { Self.number($0, digits: 1) }
                    case .year: music.year.map { Self.number($0, digits: 4) }
                    case .genre: music.genre
                    case .composer: music.composer
                    default: nil
                }
            case .video(let video):
                switch tag {
                    case .title: video.title
                    case .show: video.show
                    case .season: video.season.map { Self.number($0) }
                    case .episode: video.episode.map { Self.number($0) }
                    case .make: video.make
                    case .camera: video.camera
                    default: video.captured.flatMap { Self.part(tag, of: $0) }
                }
        }
    }

    private static func part(_ tag: PathTag, of date: CaptureDate) -> String? {
        switch tag {
            case .year: number(date.year, digits: 4)
            case .month: number(date.month)
            case .day: number(date.day)
            case .hour: number(date.hour)
            case .minute: number(date.minute)
            case .second: number(date.second)
            default: nil
        }
    }

    /// With zeros in front, so names sort by number
    private static func number(_ value: Int, digits: Int = 2) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, digits - text.count)) + text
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
