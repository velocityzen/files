import Foundation

/// A track to cut from an audio file.
///
/// Use ``CueSheet/plan(cuePath:)`` to get the tracks of a cue sheet. You can change a track before
/// you cut it, for example to give it a different file name.
public struct CueTrack: Sendable, Equatable {
    /// The number of the track.
    public var number: Int
    /// The path of the audio file that contains the track.
    public var source: String
    /// The time at which the track starts in the audio file.
    public var start: CueTime
    /// The time at which the track ends, or `nil` if it continues to the end of the audio file.
    public var end: CueTime?
    /// The name of the new file, with its extension.
    public var fileName: String
    /// The tags to write to the new file.
    public var tags: AudioTags

    /// Creates a track.
    ///
    /// - Parameters:
    ///   - number: The number of the track.
    ///   - source: The path of the audio file that contains the track.
    ///   - start: The time at which the track starts.
    ///   - end: The time at which the track ends, or `nil` for the end of the audio file.
    ///   - fileName: The name of the new file, with its extension.
    ///   - tags: The tags to write to the new file.
    public init(
        number: Int, source: String, start: CueTime, end: CueTime?, fileName: String,
        tags: AudioTags
    ) {
        self.number = number
        self.source = source
        self.start = start
        self.end = end
        self.fileName = fileName
        self.tags = tags
    }
}
