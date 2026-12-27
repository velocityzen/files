import FP
import Foundation
import ImageTags

extension MediaFile {
    /// Reads the information about a media file that a ``PathPattern`` can use.
    ///
    /// Leave out the tags or the date if you do not need them. This is faster, and without the tags
    /// it also works for a file whose tags are damaged.
    ///
    /// - Parameters:
    ///   - kind: The kind of the file. Use ``MediaKind/init(fileName:)`` to find it.
    ///   - path: The path of the file.
    ///   - includingTags: Pass `false` to leave all tags empty.
    ///   - includingModificationDate: Pass `false` to leave ``modificationDate`` empty.
    /// - Returns: The file, or an error if its tags cannot be read.
    public static func read(
        _ kind: MediaKind, from path: String, includingTags: Bool = true,
        includingModificationDate: Bool = true
    ) -> Result<MediaFile, MediaTagsError> {
        let tags = includingTags ? MediaTags.read(kind, from: path) : .success(.none(of: kind))
        return tags.map { tags in
            MediaFile(
                name: (path as NSString).lastPathComponent,
                modificationDate: includingModificationDate
                    ? (try? fileAttributes(at: path).get())?.modificationDate : nil,
                tags: tags, path: path)
        }
    }

    /// The tags that have a value, with the text that each one has in a path.
    public var values: [(tag: PathTag, text: String)] {
        PathTag.tags(of: tags.kind).compactMap { tag in value(tag).map { (tag, $0.text) } }
    }
}

extension MediaTags {
    /// The kind of file to which the tags belong.
    var kind: MediaKind {
        switch self {
            case .image: .image
            case .music: .music
            case .video: .video
        }
    }
}
