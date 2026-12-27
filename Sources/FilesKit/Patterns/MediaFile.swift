import Foundation
import ImageTags
import MusicTags
import VideoTags

/// The tags of a media file of any kind.
public enum MediaTags: Sendable, Equatable {
    /// The tags of an image file.
    case image(ImageTags)
    /// The tags of a music file.
    case music(MusicTags)
    /// The tags of a video file.
    case video(VideoTags)

    /// Reads the tags of a media file.
    ///
    /// - Parameters:
    ///   - kind: The kind of the file. Use ``MediaKind/init(fileName:)`` to find it.
    ///   - path: The path of the file.
    /// - Returns: The tags, or an error if the file cannot be read, is damaged, or is not in a
    ///   supported format.
    public static func read(_ kind: MediaKind, from path: String) -> Result<
        MediaTags, MediaTagsError
    > {
        switch kind {
            case .image: ImageTags.read(from: path).map(MediaTags.image)
            case .music: MusicTags.read(from: path).map(MediaTags.music)
            case .video: VideoTags.read(from: path).map(MediaTags.video)
        }
    }

    /// Returns tags without values.
    static func none(of kind: MediaKind) -> MediaTags {
        switch kind {
            case .image: .image(ImageTags())
            case .music: .music(MusicTags())
            case .video: .video(VideoTags())
        }
    }
}

/// A media file with all the information that a ``PathPattern`` can use.
///
/// Use ``read(_:from:includingTags:includingModificationDate:)`` to get this information from a
/// file.
public struct MediaFile: Sendable, Equatable {
    /// The name of the file with its extension, but without its folder.
    public let name: String
    /// The date at which the file was last changed, or `nil` if it is not known.
    public let modificationDate: Date?
    /// The tags of the file.
    public let tags: MediaTags
    /// The path of the file. It helps to find the other files of the same album.
    let path: String
    /// The largest numbers of the album or show. Before `countedTogether()`, these are the numbers
    /// of this file only.
    var biggest: BiggestNumbers

    /// Creates a media file from known values.
    ///
    /// - Parameters:
    ///   - name: The name of the file with its extension.
    ///   - modificationDate: The date at which the file was last changed.
    ///   - tags: The tags of the file.
    ///   - path: The path of the file. ``Swift/Array/countedTogether()`` uses it to find files
    ///     that belong together. The default is the name of the file.
    public init(name: String, modificationDate: Date?, tags: MediaTags, path: String? = nil) {
        self.name = name
        self.modificationDate = modificationDate
        self.tags = tags
        self.path = path ?? name
        self.biggest = BiggestNumbers(tags)
    }

    /// Returns the value of a tag, or `nil` if the file has none.
    func value(_ tag: PathTag) -> TagValue? {
        switch tag {
            case .file: .text(String(FileName.split(name).stem))
            case .modifiedYear: modifiedDay.map { .number($0.year, digits: 4) }
            case .modifiedMonth: modifiedDay.map { .number($0.month) }
            case .modifiedDay: modifiedDay.map { .number($0.day) }
            default:
                switch tags {
                    case .image(let image): Self.value(tag, of: image)
                    case .music(let music): Self.value(tag, of: music, biggest)
                    case .video(let video): Self.value(tag, of: video, biggest)
                }
        }
    }

    private static func value(_ tag: PathTag, of image: ImageTags) -> TagValue? {
        switch tag {
            case .make: image.cameraMake.map(TagValue.text)
            case .camera: image.cameraModel.map(TagValue.text)
            case .lens: image.lens.map(TagValue.text)
            default: image.captureDate.flatMap { part(tag, of: $0) }
        }
    }

    private static func value(
        _ tag: PathTag, of music: MusicTags, _ biggest: BiggestNumbers
    ) -> TagValue? {
        switch tag {
            case .title: music.title.map(TagValue.text)
            case .artist: music.artist.map(TagValue.text)
            case .album: music.album.map(TagValue.text)
            case .albumArtist: music.albumArtist.map(TagValue.text)
            case .track: music.track.map { .number($0, biggest: biggest.track) }
            case .disc: music.disc.map { .number($0, digits: 1, biggest: biggest.disc) }
            case .year: music.year.map { .number($0, digits: 4) }
            case .genre: music.genre.map(TagValue.text)
            case .composer: music.composer.map(TagValue.text)
            default: nil
        }
    }

    private static func value(
        _ tag: PathTag, of video: VideoTags, _ biggest: BiggestNumbers
    ) -> TagValue? {
        switch tag {
            case .title: video.title.map(TagValue.text)
            case .show: video.show.map(TagValue.text)
            case .season: video.season.map { .number($0, biggest: biggest.season) }
            case .episode: video.episode.map { .number($0, biggest: biggest.episode) }
            case .make: video.cameraMake.map(TagValue.text)
            case .camera: video.cameraModel.map(TagValue.text)
            default: video.captureDate.flatMap { part(tag, of: $0) }
        }
    }

    /// Returns one part of a date, or `nil` if the tag is not a part of a date.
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

    /// The day on which the file was last changed, in UTC.
    ///
    /// With the local time zone, a file can get a different path if the computer moves to another
    /// time zone.
    private var modifiedDay: (year: Int, month: Int, day: Int)? {
        modificationDate.flatMap { date in
            let parts = Self.utc.dateComponents([.year, .month, .day], from: date)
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
