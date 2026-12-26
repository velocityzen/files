import Foundation
import ImageTags
import MusicTags
import VideoTags

/// The kinds of files that have tags. A kind has its own tags, and its own pattern.
public enum MediaKind: String, CaseIterable, Sendable {
    case image
    case music
    case video

    /// The kind that a file's name says it is, by its extension, or nil if it is none of them
    public init?(fileName: String) {
        guard let pathExtension = FileName.split(fileName).pathExtension?.lowercased(),
            let kind = Self.allCases.first(where: { $0.fileExtensions.contains(pathExtension) })
        else {
            return nil
        }
        self = kind
    }

    /// In lower case, without the dot
    public var fileExtensions: Set<String> {
        switch self {
            case .image: ImageTags.fileExtensions
            case .music: MusicTags.fileExtensions
            case .video: VideoTags.fileExtensions
        }
    }
}
