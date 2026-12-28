import Bytes
import BytesReader
import FileType

extension TagFormat<VideoTags> {
    /// MP4, M4V and QuickTime files.
    static let mp4 = TagFormat(
        types: Movie.types,
        fileExtensions: ["mp4", "m4v", "mov"],
        read: MP4.tags(in:))

    /// Matroska and WebM files.
    static let matroska = TagFormat(
        types: [.mkv, .webm],
        fileExtensions: ["mkv", "webm"],
        read: Matroska.tags(in:))

    /// AVI files.
    static let avi = TagFormat(
        types: [.avi],
        fileExtensions: ["avi"],
        read: AVI.tags(in:))
}
