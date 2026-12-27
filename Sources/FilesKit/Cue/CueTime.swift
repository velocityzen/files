import Foundation

/// A time in a cue sheet.
///
/// Cue sheets count time in CD frames. One second has 75 frames. The text form is `mm:ss:ff`, for
/// minutes, seconds and frames.
///
/// ```swift
/// let time = CueTime("03:25:40")
/// time?.samples(atSampleRate: 44_100)  // 9064020
/// ```
public struct CueTime: Sendable, Hashable, Comparable, CustomStringConvertible {
    /// The number of CD frames in one second.
    public static let framesPerSecond = 75
    /// The start of an audio file.
    public static let zero = CueTime(frames: 0)

    /// The time as a number of CD frames.
    public let frames: Int

    /// Creates a time from a number of CD frames.
    ///
    /// - Parameter frames: The number of CD frames. One second has 75 frames.
    public init(frames: Int) {
        self.frames = frames
    }

    /// Creates a time from its text form, such as `03:25:40`.
    ///
    /// The number of minutes can be larger than 99, because an audio file can be longer than a CD.
    /// The result is `nil` if a part is missing or is not a number, or if the seconds or the frames
    /// are out of range.
    ///
    /// - Parameter text: The minutes, seconds and frames, with colons between them.
    public init?(_ text: some StringProtocol) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        // `Int` also accepts a sign, such as "+1" or "-0". This compares Unicode scalars, because
        // a digit and an accent after it are one `Character`.
        guard parts.count == 3,
            parts.allSatisfy({ $0.unicodeScalars.allSatisfy(\.isASCIIDigit) }),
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

    /// The text form of the time, such as `03:25:40`.
    public var description: String {
        let seconds = frames / Self.framesPerSecond
        return String(
            format: "%02ld:%02ld:%02ld", seconds / 60, seconds % 60,
            frames % Self.framesPerSecond)
    }

    /// Returns the number of samples from the start of an audio file to this time.
    ///
    /// The result is exact for all common sample rates, because each of them is a multiple of 75.
    /// It is `Int64.max`, which is after the end of any file, in these cases:
    ///
    /// - The number of samples is too large for `Int64`.
    /// - The sample rate is not valid, such as zero, a negative number or infinity.
    ///
    /// - Parameter sampleRate: The number of samples in one second.
    public func samples(atSampleRate sampleRate: Double) -> Int64 {
        guard let rate = Int64(exactly: sampleRate.rounded()), rate > 0 else {
            return .max
        }
        // Calculate the whole seconds and the other frames separately. The product of all frames
        // and the rate can overflow, although the number of samples itself fits.
        let framesPerSecond = Int64(Self.framesPerSecond)
        let (seconds, leftover) = Int64(frames).quotientAndRemainder(dividingBy: framesPerSecond)
        let (secondSamples, overflow) = seconds.multipliedReportingOverflow(by: rate)
        // This is less than one second, so the result is less than the rate and always fits
        let leftoverSamples = framesPerSecond.dividingFullWidth(
            leftover.multipliedFullWidth(by: rate)
        )
        .quotient
        let (total, totalOverflow) = secondSamples.addingReportingOverflow(leftoverSamples)
        guard !overflow, !totalOverflow else {
            return frames < 0 ? .min : .max
        }
        return total
    }

    /// Returns `true` if the first time is before the second.
    public static func < (lhs: CueTime, rhs: CueTime) -> Bool {
        lhs.frames < rhs.frames
    }
}
