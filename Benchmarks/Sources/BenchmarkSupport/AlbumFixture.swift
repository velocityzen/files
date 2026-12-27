import Foundation

#if canImport(AVFoundation)
import AVFoundation
#endif

/// A cue sheet and its audio file, for benchmarks.
///
/// Create the files in the setup of a benchmark and remove them in its teardown.
public struct AlbumFixture: Sendable {
    /// The path of the temporary folder.
    public let root: String
    /// The number of tracks.
    public let tracks: Int
    /// The length of each track, in seconds.
    public let secondsPerTrack: Int
    /// The extension of the audio file: `wav` or `flac`.
    public let format: String

    /// The path of the cue sheet.
    public var cuePath: String { root + "/album.cue" }
    /// The path of the audio file.
    public var audioPath: String { root + "/album.\(format)" }
    /// The path of the folder for the tracks.
    public var output: String { root + "/tracks" }

    /// Creates a fixture with a new temporary path. It does not write any files.
    ///
    /// - Parameters:
    ///   - tracks: The number of tracks.
    ///   - secondsPerTrack: The length of each track, in seconds.
    ///   - format: The extension of the audio file: `wav` or `flac`.
    public init(tracks: Int, secondsPerTrack: Int = 3, format: String = "wav") {
        self.tracks = tracks
        self.secondsPerTrack = secondsPerTrack
        self.format = format
        self.root = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("files-benchmark-\(UUID().uuidString)")
    }

    /// The text of the cue sheet, in the form that CD rippers write.
    ///
    /// It has the tags of the album first. Each track has a title, a performer, a pause and a
    /// start.
    public var cueSheet: String {
        let header = """
            REM GENRE "Post Rock"
            REM DATE 2004
            PERFORMER "The Band"
            TITLE "The Album"
            FILE "album.\(format)" WAVE

            """
        return header
            + (1...tracks).map { number in
                let start = (number - 1) * secondsPerTrack
                return """
                      TRACK \(Self.twoDigits(number)) AUDIO
                        TITLE "Song number \(number)"
                        PERFORMER "The Band"
                        INDEX 00 \(Self.time(seconds: max(0, start - 1)))
                        INDEX 01 \(Self.time(seconds: start))

                    """
            }
            .joined()
    }

    /// Writes the cue sheet and an empty audio file. The plan of the tracks needs nothing more.
    public func createSheet() throws {
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        try cueSheet.write(toFile: cuePath, atomically: true, encoding: .utf8)
        FileManager.default.createFile(atPath: audioPath, contents: nil)
    }

    /// Deletes all files of the fixture.
    public func remove() {
        try? FileManager.default.removeItem(atPath: root)
    }

    /// Returns a time in the form `mm:ss:ff`.
    private static func time(seconds: Int) -> String {
        "\(twoDigits(seconds / 60)):\(twoDigits(seconds % 60)):00"
    }

    private static func twoDigits(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }
}

#if canImport(AVFoundation)
extension AlbumFixture {
    /// A Boolean value that indicates whether this process can write audio files.
    ///
    /// SwiftPM runs benchmarks in a sandbox, which blocks the audio services that `AVAudioFile`
    /// needs. Use `swift package --disable-sandbox benchmark` to measure cuts.
    public static let canWriteAudio: Bool = {
        let probe = AlbumFixture(tracks: 1, secondsPerTrack: 1, format: "flac")
        defer { probe.remove() }
        return (try? probe.createAlbum()) != nil
    }()

    /// Writes the cue sheet and an audio file with stereo noise at 44.1 kHz.
    ///
    /// A WAV file has 16 bits, and a FLAC file has 24 bits.
    public func createAlbum() throws {
        try createSheet()
        var settings: [String: Any] = [AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 2]
        if format == "flac" {
            settings[AVFormatIDKey] = kAudioFormatFLAC
        } else {
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = false
        }

        let file = try AVAudioFile(
            forWriting: URL(fileURLWithPath: audioPath), settings: settings,
            commonFormat: .pcmFormatInt32, interleaved: false)
        let frames = AVAudioFrameCount(44_100 * secondsPerTrack * tracks)
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: frames),
            let channels = buffer.int32ChannelData
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        buffer.frameLength = frames
        var state: UInt32 = 0x1234_5678
        for channel in 0..<2 {
            for frame in 0..<Int(frames) {
                state = state &* 1_664_525 &+ 1_013_904_223
                // The low byte is zero, so that a FLAC file with 24 bits keeps each sample
                channels[channel][frame] = (Int32(bitPattern: state) >> 8) << 8
            }
        }
        try file.write(from: buffer)
        file.close()
    }
}
#endif
