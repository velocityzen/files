import Foundation

/// An error that occurs while a track is cut from an audio file.
public enum CueCutError: Error, Sendable, Equatable, LocalizedError {
    /// A file already exists at this path, and the caller did not permit to replace it.
    case outputExists(String)
    /// The track has the same path as an audio file from which tracks are cut.
    case outputIsSource(String)
    /// The track has the same path as another track of the same cut.
    case outputIsTrack(String)
    /// The item at the path of the track is a folder, a link or a special item. A track replaces
    /// only a file.
    case outputIsNotFile(String)
    /// The track starts after the end of its audio file.
    case startPastEnd(track: Int)
    /// The audio file at this path has an encoding or a bit depth that cannot be cut without loss.
    case unsupportedAudio(String)
    /// The audio file at this path is damaged, or it ends too early.
    case damagedAudio(String)
    /// The audio file cannot be read or written.
    case audio(path: String, reason: String)
    /// A file system operation failed.
    case fileSystem(FileSystemError)
    /// The tags of the track cannot be written.
    case tags(FLACTagsError)
    /// The audio file at this path needs FFmpeg, but FFmpeg is not installed.
    case ffmpegNotFound(String)
    /// FFmpeg cannot decode the audio file.
    case ffmpegFailed(path: String, reason: String)

    /// A description of the error for the user.
    public var errorDescription: String? {
        switch self {
            case .outputExists(let path):
                "\((path as NSString).lastPathComponent) already exists; pass --overwrite to replace it"
            case .outputIsSource(let path):
                "\(path) is a source of this cue sheet and won't be overwritten"
            case .outputIsTrack(let path):
                "\((path as NSString).lastPathComponent) is already the file of another track"
            case .outputIsNotFile(let path):
                "\(path) is not a file and won't be overwritten"
            case .startPastEnd(let track):
                "Track \(track) starts past the end of its audio file"
            case .unsupportedAudio(let path):
                "Can't cut \(path) losslessly: unsupported encoding or bit depth"
            case .damagedAudio(let path):
                "Can't cut \(path) without gaps: the audio is damaged or incomplete"
            case .audio(let path, let reason):
                "Could not process the audio in \(path): \(reason)"
            case .fileSystem(let error):
                error.localizedDescription
            case .tags(let error):
                error.localizedDescription
            case .ffmpegNotFound(let path):
                "\(path) needs ffmpeg to decode; install it with `brew install ffmpeg`"
            case .ffmpegFailed(let path, let reason):
                "ffmpeg could not decode \(path): \(reason)"
        }
    }
}

/// A track that was cut from its audio file and written to a new file.
public struct CueTrackOutput: Sendable, Equatable {
    /// The track.
    public let track: CueTrack
    /// The path of the new file.
    public let path: String
    /// The length of the track, in sample frames.
    ///
    /// Divide it by the sample rate of the file to get the length in seconds.
    public let frames: Int64
}

/// An error that belongs to one track of a cue sheet.
public struct CueTrackError: Error, Sendable, Equatable, LocalizedError {
    /// The track that cannot be cut.
    public let track: CueTrack
    /// The reason why the track cannot be cut.
    public let error: CueCutError

    /// A description of the error for the user.
    public var errorDescription: String? {
        error.localizedDescription
    }
}

/// The result of cutting one track.
public typealias CueTrackResult = Result<CueTrackOutput, CueTrackError>
