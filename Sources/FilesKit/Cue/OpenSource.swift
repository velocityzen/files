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
            return .success(linearPCMFormat(description))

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
private func linearPCMFormat(_ description: AudioStreamBasicDescription) -> AVAudioCommonFormat {
    if description.mFormatFlags & kAudioFormatFlagIsFloat != 0 {
        return description.mBitsPerChannel > 32 ? .pcmFormatFloat64 : .pcmFormatFloat32
    }
    return description.mBitsPerChannel <= 16 ? .pcmFormatInt16 : .pcmFormatInt32
}
#endif
