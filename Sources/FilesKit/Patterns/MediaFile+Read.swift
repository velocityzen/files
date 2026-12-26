import FP
import Foundation
import ImageTags

extension MediaFile {
    /// Reads the file at `path`. What nobody asks for costs nothing, and a file with damaged
    /// tags can still give its name and its date.
    public static func read(
        _ kind: MediaKind, from path: String, withTags: Bool = true, withDate: Bool = true
    ) -> Result<MediaFile, MediaTagsError> {
        let tags = withTags ? MediaTags.read(kind, from: path) : .success(.none(of: kind))
        return tags.map { tags in
            MediaFile(
                name: (path as NSString).lastPathComponent,
                modified: withDate ? (try? fileAttributes(at: path).get())?.modificationDate : nil,
                tags: tags, path: path)
        }
    }

    /// The tags that have a value, each with the text that a pattern puts in its place
    public var values: [(tag: PathTag, text: String)] {
        PathTag.tags(of: tags.kind).compactMap { tag in value(tag).map { (tag, $0.text) } }
    }
}

extension MediaTags {
    var kind: MediaKind {
        switch self {
            case .image: .image
            case .music: .music
            case .video: .video
        }
    }
}
