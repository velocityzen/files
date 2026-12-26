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

    static let matroska = TagFormat(
        fileExtensions: ["mkv", "webm"],
        recognizes: { $0.starts(with: Matroska.marker) },
        read: Matroska.tags(in:))

    static let avi = TagFormat(
        fileExtensions: ["avi"],
        recognizes: { $0.name(at: 0) == "RIFF" && $0.name(at: 8) == "AVI " },
        read: AVI.tags(in:))
}
