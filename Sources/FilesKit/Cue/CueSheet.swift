import Foundation

/// The content of a cue sheet, which describes the tracks of an album.
///
/// If a whole CD is in one audio file, a cue sheet says where each track starts. Use
/// ``load(from:encoding:)`` to read a cue sheet, ``plan(cuePath:)`` to find the tracks, and
/// `cutTracks(_:to:overwrite:)` to write each track to a separate file.
public struct CueSheet: Sendable, Equatable {
    /// The title of the album.
    public var title: String?
    /// The artist of the album.
    public var performer: String?
    /// The songwriter of the album.
    public var songwriter: String?
    /// The genre of the album, from a `REM GENRE` line.
    public var genre: String?
    /// The date of the album, from a `REM DATE` line. It is usually a year.
    public var date: String?
    /// The number of the disc in the album, from a `REM DISCNUMBER` line.
    public var discNumber: String?
    /// The number of discs in the album, from a `REM TOTALDISCS` line.
    public var totalDiscs: String?
    /// The names of the audio files, from the `FILE` lines in their order.
    public var files: [String] = []
    /// The tracks, in the order of the cue sheet.
    public var tracks: [Track] = []

    /// A track in a cue sheet.
    public struct Track: Sendable, Equatable {
        /// The number of the track.
        public var number: Int
        /// The title of the track.
        public var title: String?
        /// The artist of the track, if the cue sheet has one.
        public var performer: String?
        /// The songwriter of the track, if the cue sheet has one.
        public var songwriter: String?
        /// The International Standard Recording Code of the track.
        public var isrc: String?
        /// The positions from the `INDEX` lines, by the number of the index.
        ///
        /// The track starts at index 1. Index 0 is the start of the pause before the track, which
        /// can be at the end of the previous audio file.
        public var indexes: [Int: Position] = [:]

        /// Creates a track without a title and without positions.
        ///
        /// - Parameter number: The number of the track.
        public init(number: Int) {
            self.number = number
        }

        /// The position at which the track starts, or `nil` if the cue sheet has no `INDEX 01`.
        public var start: Position? {
            indexes[1]
        }
    }

    /// A position in one of the audio files of a cue sheet.
    public struct Position: Sendable, Equatable {
        /// The index of the audio file in ``CueSheet/files``.
        public var file: Int
        /// The time from the start of the audio file.
        public var time: CueTime

        /// Creates a position.
        ///
        /// - Parameters:
        ///   - file: The index of the audio file in ``CueSheet/files``.
        ///   - time: The time from the start of the audio file.
        public init(file: Int, time: CueTime) {
            self.file = file
            self.time = time
        }
    }

    /// Creates a cue sheet without files and tracks.
    public init() {}
}
