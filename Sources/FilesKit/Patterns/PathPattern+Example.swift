import Foundation
import ImageTags
import MusicTags
import VideoTags

extension PathPattern {
    /// The path of a file that is made up, so a user sees what the pattern does without a file.
    /// It has a value for every tag, and most texts are the name of their tag.
    public var example: String? {
        try? path(for: .example(of: kind)).get()
    }
}

extension MediaFile {
    fileprivate static func example(of kind: MediaKind) -> MediaFile {
        // 26 December 2026, 13:14:15
        let modified = Date(timeIntervalSince1970: 1_798_290_855)
        let captured = CaptureDate(year: 2026, month: 12, day: 26, hour: 13, minute: 14, second: 15)
        return switch kind {
            case .image:
                MediaFile(
                    name: "IMG_0001.JPG", modified: modified,
                    tags: .image(
                        ImageTags(captured: captured, make: "Make", camera: "Camera", lens: "Lens"))
                )
            case .music:
                MediaFile(
                    name: "File.flac", modified: modified,
                    tags: .music(
                        MusicTags(
                            title: "Title", artist: "Artist", album: "Album",
                            albumArtist: "Album Artist", track: 3, trackTotal: 12, disc: 1,
                            discTotal: 2, year: 2026, genre: "Genre", composer: "Composer")))
            case .video:
                MediaFile(
                    name: "MOV_0001.MOV", modified: modified,
                    tags: .video(
                        VideoTags(
                            title: "Title", show: "Show", season: 1, episode: 7,
                            captured: captured, make: "Make", camera: "Camera")))
        }
    }
}
