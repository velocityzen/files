#if canImport(AVFoundation)
import AVFoundation
import FP
import FPBracket

/// Opens an audio file in its default processing format, to find out how it is encoded.
func openAudioFile(at path: String) -> Result<AVAudioFile, CueCutError> {
    Result { try AVAudioFile(forReading: URL(fileURLWithPath: path)) }
        .mapError { audioError($0, path: path) }
}

/// Opens an audio file to read its samples in a specific format.
///
/// The samples are not interleaved, so each channel is in a separate part of the buffer.
///
/// - Parameters:
///   - path: The path of the file.
///   - commonFormat: The format of the samples.
func openAudioFile(at path: String, commonFormat: AVAudioCommonFormat) -> Result<
    AVAudioFile, CueCutError
> {
    Result {
        try AVAudioFile(
            forReading: URL(fileURLWithPath: path), commonFormat: commonFormat, interleaved: false)
    }
    .mapError { audioError($0, path: path) }
}

/// Creates an audio file for as long as the body of the bracket runs.
///
/// The bracket closes the file when the body returns. The file is complete on disk only after that.
///
/// - Parameters:
///   - path: The path of the new file. Its extension decides the type of the file.
///   - settings: The settings of the encoder.
///   - commonFormat: The format of the samples that the body writes.
func audioOutput(
    at path: String,
    settings: [String: Any],
    commonFormat: AVAudioCommonFormat
) -> Bracket<AVAudioFile, CueCutError> {
    Bracket(
        acquire: {
            Result {
                try AVAudioFile(
                    forWriting: URL(fileURLWithPath: path), settings: settings,
                    commonFormat: commonFormat, interleaved: false)
            }
            .mapError { audioError($0, path: path) }
        },
        dispose: { file in
            file.close()
            return .success(())
        }
    )
}

/// Makes a buffer for samples.
///
/// - Parameters:
///   - format: The format of the samples.
///   - capacity: The maximum number of sample frames in the buffer.
///   - path: The path of the audio file, for an error message.
func makePCMBuffer(for format: AVAudioFormat, capacity: AVAudioFrameCount, path: String)
    -> Result<AVAudioPCMBuffer, CueCutError>
{
    .fromOptional(
        AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity),
        error: .unsupportedAudio(path))
}

/// Reads sample frames from the current position of a file into a buffer.
func readFrames(
    _ count: AVAudioFrameCount,
    from file: AVAudioFile,
    into buffer: AVAudioPCMBuffer
) -> Result<Void, CueCutError> {
    Result { try file.read(into: buffer, frameCount: count) }
        .mapError { audioError($0, path: file.url.path(percentEncoded: false)) }
}

/// Writes all sample frames of a buffer to the end of a file.
func writeFrames(_ buffer: AVAudioPCMBuffer, to file: AVAudioFile) -> Result<Void, CueCutError> {
    Result { try file.write(from: buffer) }
        .mapError { audioError($0, path: file.url.path(percentEncoded: false)) }
}

/// Converts an error of Core Audio to a ``CueCutError``.
private func audioError(_ error: any Error, path: String) -> CueCutError {
    .audio(path: path, reason: error.localizedDescription)
}
#endif
