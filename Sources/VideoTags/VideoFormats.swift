import Foundation
import MediaBytes

extension TagFormat<VideoTags> {
    static let mp4 = TagFormat(
        fileExtensions: ["mp4", "m4v", "mov"],
        // Old QuickTime files start with any of their boxes
        recognizes: { start in
            start.name(at: 4).map {
                ["ftyp", "moov", "mdat", "wide", "free", "skip"].contains($0)
            } == true
        },
        read: MP4.tags(in:))
}
