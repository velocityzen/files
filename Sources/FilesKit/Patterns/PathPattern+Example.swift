import Foundation
import ImageTags
import MusicTags
import VideoTags

extension PathPattern {
    /// The path that the pattern gives to a sample file.
    ///
    /// Use it to show the effect of a pattern before there is a real file. The sample file has a
    /// value for each tag. Most values are the name of their tag, such as `Artist`.
    public var example: String? {
        try? path(for: .example(of: kind)).get()
    }
}

extension MediaFile {
    /// Returns a sample file with a value for each tag of its kind.
    fileprivate static func example(of kind: MediaKind) -> MediaFile {
        // 26 December 2026, 13:14:15
        let modified = Date(timeIntervalSince1970: 1_798_290_855)
        let captured = CaptureDate(year: 2026, month: 12, day: 26, hour: 13, minute: 14, second: 15)
        return switch kind {
            case .image:
                MediaFile(
                    name: "IMG_0001.JPG", modificationDate: modified,
                    tags: .image(
                        ImageTags(
                            captureDate: captured, cameraMake: "Make", cameraModel: "Camera",
                            lens: "Lens"))
                )
            case .music:
                MediaFile(
                    name: "File.flac", modificationDate: modified,
                    tags: .music(
                        MusicTags(
                            title: "Title", artist: "Artist", album: "Album",
                            albumArtist: "Album Artist", track: 3, trackTotal: 12, disc: 1,
                            discTotal: 2, year: 2026, genre: "Genre", composer: "Composer")))
            case .video:
                MediaFile(
                    name: "MOV_0001.MOV", modificationDate: modified,
                    tags: .video(
                        VideoTags(
                            title: "Title", show: "Show", season: 1, episode: 7,
                            captureDate: captured, cameraMake: "Make", cameraModel: "Camera")))
        }
    }
}
