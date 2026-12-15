import Foundation

/// A position in a cue sheet, in CD frames (75 per second)
public struct CueTime: Sendable, Hashable, Comparable, CustomStringConvertible {
    public static let framesPerSecond = 75
    public static let zero = CueTime(frames: 0)

    public let frames: Int

    public init(frames: Int) {
        self.frames = frames
    }

    /// Parses "mm:ss:ff" (minutes may exceed 99 for long files); nil for a time with an empty
    /// field, a field that is not all digits, or too many minutes to count in frames
    public init?(_ text: some StringProtocol) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        // `Int` also takes a sign, as in "+1" or "-0"
        guard parts.count == 3,
            parts.allSatisfy({ $0.allSatisfy { ("0"..."9").contains($0) } }),
            let minutes = Int(parts[0]), let seconds = Int(parts[1]), let frames = Int(parts[2]),
            minutes >= 0, (0..<60).contains(seconds), (0..<Self.framesPerSecond).contains(frames)
        else {
            return nil
        }
        let (minuteFrames, overflow) = minutes.multipliedReportingOverflow(
            by: 60 * Self.framesPerSecond)
        let (total, totalOverflow) = minuteFrames.addingReportingOverflow(
            seconds * Self.framesPerSecond + frames)
        guard !overflow, !totalOverflow else {
            return nil
        }
        self.frames = total
    }

    public var description: String {
        let seconds = frames / Self.framesPerSecond
        return String(
            format: "%02ld:%02ld:%02ld", seconds / 60, seconds % 60,
            frames % Self.framesPerSecond)
    }

    /// Sample offset at a sample rate; CD frames divide evenly at all common rates. A cue
    /// sheet can hold a time too long to count in samples; its offset is `Int64.max`, past the
    /// end of any file. So is every offset at a rate that does not round to a positive whole
    /// number of samples a second, such as 0, a negative rate, NaN or infinity.
    public func samples(atSampleRate sampleRate: Double) -> Int64 {
        guard let rate = Int64(exactly: sampleRate.rounded()), rate > 0 else {
            return .max
        }
        let (product, overflow) = Int64(frames).multipliedReportingOverflow(by: rate)
        guard !overflow else {
            return frames < 0 ? .min : .max
        }
        return product / Int64(Self.framesPerSecond)
    }

    public static func < (lhs: CueTime, rhs: CueTime) -> Bool {
        lhs.frames < rhs.frames
    }
}
