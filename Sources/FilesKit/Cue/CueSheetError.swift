import Foundation

/// An error that occurs while a cue sheet is read or its tracks are planned.
///
/// The first line of a cue sheet has the number 1.
public enum CueSheetError: Error, Sendable, Equatable, LocalizedError {
    /// The cue sheet at this path cannot be read.
    case unreadable(String)
    /// The file at this path is larger than 1 MiB, so it is not a cue sheet.
    case tooLarge(String)
    /// The encoding of the cue sheet at this path cannot be detected.
    case unknownEncoding(String)
    /// An `INDEX` line has a time that is not valid.
    case invalidTime(line: Int, String)
    /// A `TRACK` line has a number that is not valid.
    case invalidTrackNumber(line: Int, String)
    /// A `TRACK` line comes before the first `FILE` line.
    case trackOutsideFile(line: Int)
    /// An `INDEX` line comes before the first `TRACK` line.
    case indexOutsideTrack(line: Int)
    /// The cue sheet has no tracks.
    case noTracks
    /// The track has no `INDEX 01`, so its start is not known.
    case missingStart(track: Int)
    /// The track starts before the previous track, or at the same time.
    case tracksOutOfOrder(track: Int)
    /// The audio file with this name is not in the folder of the cue sheet.
    case missingAudioFile(String)
    /// The audio file at this path has a format that is not supported.
    case unsupportedFormat(String)

    /// A description of the error for the user.
    public var errorDescription: String? {
        switch self {
            case .unreadable(let path):
                "Could not read cue sheet \(path)"
            case .tooLarge(let path):
                "\(path) is too large for a cue sheet"
            case .unknownEncoding(let path):
                "Could not detect the text encoding of \(path); pass --encoding"
            case .invalidTime(let line, let text):
                "Line \(line): invalid time '\(text)', expected mm:ss:ff"
            case .invalidTrackNumber(let line, let text):
                "Line \(line): invalid track number '\(text)'"
            case .trackOutsideFile(let line):
                "Line \(line): TRACK before any FILE"
            case .indexOutsideTrack(let line):
                "Line \(line): INDEX before any TRACK"
            case .noTracks:
                "The cue sheet has no tracks"
            case .missingStart(let track):
                "Track \(track) has no INDEX 01"
            case .tracksOutOfOrder(let track):
                "Track \(track) starts before the track it follows"
            case .missingAudioFile(let name):
                "Audio file \(name) not found next to the cue sheet"
            case .unsupportedFormat(let path):
                "Unsupported audio format: \(path) (supported: flac, wav, aiff, ape, wv)"
        }
    }
}
