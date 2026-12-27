import BytesReader
import Foundation

extension TagFormat<VideoTags> {
    /// MP4, M4V and QuickTime files.
    static let mp4 = TagFormat(
        fileExtensions: ["mp4", "m4v", "mov"],
        // An old QuickTime file can start with any of these boxes
        recognizes: { start in
            start.name(at: 4).map {
                ["ftyp", "moov", "mdat", "wide", "free", "skip"].contains($0)
            } == true
        },
        read: MP4.tags(in:))

    /// Matroska and WebM files.
    static let matroska = TagFormat(
        fileExtensions: ["mkv", "webm"],
        recognizes: { $0.starts(with: Matroska.marker) },
        read: Matroska.tags(in:))

    /// AVI files.
    static let avi = TagFormat(
        fileExtensions: ["avi"],
        recognizes: { $0.name(at: 0) == "RIFF" && $0.name(at: 8) == "AVI " },
        read: AVI.tags(in:))
}
