#if canImport(AVFoundation)
import AVFoundation
import FP
import FPBracket

/// An open audio file from which tracks are cut.
struct OpenSource {
    /// The path of the original audio file, for an error message.
    let path: String
    let file: AVAudioFile
    /// The format in which samples are read and written. It keeps each sample as it is.
    let clientFormat: AVAudioCommonFormat
}

/// Opens an audio file for as long as the body of the bracket runs.
///
/// FFmpeg decodes a Monkey's Audio or WavPack file to a temporary file first. The bracket deletes
/// that file when the body returns.
///
/// - Parameter path: The path of the audio file.
func openSource(_ path: String) -> Bracket<OpenSource, CueCutError> {
    readablePath(of: path)
        .flatMap { readable in Bracket.fromAcquire { open(readable, reportingAs: path) } }
}

/// Returns the path of a file that Core Audio can read: the file itself or a decoded copy.
private func readablePath(of path: String) -> Bracket<String, CueCutError> {
    needsFFmpeg(path) ? decodedWithFFmpeg(path) : .of(path)
}

/// Opens a file in the format that keeps its samples as they are.
///
/// - Parameters:
///   - readable: The path of the file to open.
///   - path: The path of the original audio file, for an error message.
private func open(_ readable: String, reportingAs path: String) -> Result<
    OpenSource, CueCutError
> {
    openAudioFile(at: readable)
        .flatMap { clientFormat(for: $0.fileFormat, path: path) }
        .bind { format in openAudioFile(at: readable, commonFormat: format) }
        .map { format, file in OpenSource(path: path, file: file, clientFormat: format) }
        .flatMap(checkedForGaps)
}

/// Makes sure that no audio is missing in a source.
///
/// Core Audio does not report each problem. If a packet of a FLAC file is damaged, it can skip the
/// packet and move all later audio forward. The last sample frame is then missing, so this reads it.
/// The same read finds an AIFF file that is too short. A WAV file needs a check of its own.
private func checkedForGaps(_ source: OpenSource) -> Result<OpenSource, CueCutError> {
    hasAllWAVAudio(source.file.url.path(percentEncoded: false))
        .mapError(CueCutError.fileSystem)
        .flatMap { hasAll in hasAll ? .success(()) : .failure(.damagedAudio(source.path)) }
        .flatMap { _ in readFirstAndLastFrame(of: source) }
        .as(source)
}

/// Reads the first and the last sample frame of a source. A source without any frames has nothing
/// to read.
///
/// The first read must come before the first change of the position. If the header is damaged, both
/// can fail, but only the read reports an error that Swift can catch.
private func readFirstAndLastFrame(of source: OpenSource) -> Result<Void, CueCutError> {
    guard source.file.length > 0 else {
        return .success(())
    }
    return makePCMBuffer(for: source.file.processingFormat, capacity: 1, path: source.path)
        .flatMap { buffer in
            readFrames(1, from: source, into: buffer).flatMap { _ in
                source.file.framePosition = source.file.length - 1
                return readFrames(1, from: source, into: buffer)
            }
        }
        .asUnit()
}

/// Returns the format that keeps the samples of an audio file as they are.
///
/// The format also decides the bit depth of a new FLAC file. `Int16` gives 16 bits, and `Int32`
/// gives 24 bits.
private func clientFormat(for format: AVAudioFormat, path: String) -> Result<
    AVAudioCommonFormat, CueCutError
> {
    // The pointer is valid, because the parameter keeps `format` in memory
    let description = format.streamDescription.pointee
    switch description.mFormatID {
        case kAudioFormatLinearPCM:
            return .fromOptional(linearPCMFormat(description), error: .unsupportedAudio(path))

        case kAudioFormatFLAC:
            // Core Audio uses the flags of Apple Lossless for the bit depth of a FLAC file
            switch description.mFormatFlags {
                case kAppleLosslessFormatFlag_16BitSourceData:
                    return .success(.pcmFormatInt16)
                case kAppleLosslessFormatFlag_20BitSourceData,
                    kAppleLosslessFormatFlag_24BitSourceData:
                    return .success(.pcmFormatInt32)
                default:
                    // Core Audio cannot write FLAC files with 32 bits
                    return .failure(.unsupportedAudio(path))
            }

        default:
            return .failure(.unsupportedAudio(path))
    }
}

/// Returns the format for uncompressed audio, with the smallest type that keeps all bits.
///
/// - Returns: The format, or `nil` for more than 32 bits. `AVAudioFile` writes such audio with only
///   32 bits.
private func linearPCMFormat(_ description: AudioStreamBasicDescription) -> AVAudioCommonFormat? {
    guard description.mBitsPerChannel <= 32 else {
        return nil
    }
    if description.mFormatFlags & kAudioFormatFlagIsFloat != 0 {
        return .pcmFormatFloat32
    }
    return description.mBitsPerChannel <= 16 ? .pcmFormatInt16 : .pcmFormatInt32
}
#endif
