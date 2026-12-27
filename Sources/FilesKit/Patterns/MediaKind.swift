import Foundation
import ImageTags
import MusicTags
import VideoTags

/// A kind of media file. Each kind has its own tags and its own ``PathPattern``.
public enum MediaKind: String, CaseIterable, Sendable {
    /// Photos and other images.
    case image
    /// Music and other audio files.
    case music
    /// Films, episodes and recordings.
    case video

    /// Creates the kind of a file from the extension in its name.
    ///
    /// The letter case of the extension does not matter. The result is `nil` if the extension does
    /// not belong to a supported media file.
    ///
    /// ```swift
    /// MediaKind(fileName: "IMG_0001.JPG")  // .image
    /// MediaKind(fileName: "notes.txt")  // nil
    /// ```
    ///
    /// - Parameter fileName: The name or the path of the file.
    public init?(fileName: String) {
        guard let pathExtension = FileName.split(fileName).pathExtension?.lowercased(),
            let kind = Self.allCases.first(where: { $0.fileExtensions.contains(pathExtension) })
        else {
            return nil
        }
        self = kind
    }

    /// The extensions of the files of this kind, in lowercase and without the dot.
    public var fileExtensions: Set<String> {
        switch self {
            case .image: ImageTags.fileExtensions
            case .music: MusicTags.fileExtensions
            case .video: VideoTags.fileExtensions
        }
    }
}
