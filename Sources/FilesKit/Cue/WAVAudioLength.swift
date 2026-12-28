import Bytes
import FP
import Foundation

/// The smallest length that a program writes if it does not know the length of the audio.
///
/// A program that writes to a pipe cannot correct the header at the end. FFmpeg then writes
/// `0xFFFFFFFF`, and SoX writes `0x7FFFF000`.
private let unknownLength = 0x7FFF_F000

/// Finds out whether a WAV file has all the audio that its header describes.
///
/// Core Audio reads a file that is too short without an error, because it uses the size of the file
/// and not the length in the header.
///
/// - Parameter path: The path of the file. A file in a different format always passes.
/// - Returns: `false` if the file ends before the end of its audio. The result is `true` if the
///   header does not give a length.
func hasAllWAVAudio(_ path: String) -> Result<Bool, FileSystemError> {
    fileType(at: path).flatMap { type in type == .wav ? hasAllAudio(inWAV: path) : .success(true) }
}

/// Finds out whether a file that is certainly a WAV file has all its audio.
private func hasAllAudio(inWAV path: String) -> Result<Bool, FileSystemError> {
    let withFile = ByteReader.file(at: path)
    return withFile { reader in
        audio(in: ByteSection(reader)).map { audio in
            guard let audio, let length = audio.statedSize, length < unknownLength else {
                return true
            }
            return length <= audio.content.size
        }
    }
    .mapError { FileSystemError($0, path: path) }
}

/// Finds the audio of a WAV file. The result is `nil` if there is none, because Core Audio reports
/// that error.
private func audio(in file: ByteSection) -> Result<Chunk?, ByteReaderError> {
    file.form()
        .flatMap { form in form.chunks(layout: .riff) { $0.name == "data" } }
        .map { chunks in chunks.last { $0.name == "data" } }
}

extension FileSystemError {
    /// Creates the error for a file that `ByteReader` cannot read.
    fileprivate init(_ error: ByteReaderError, path: String) {
        let reason: Reason =
            if case .unreadable(_, let code?) = error {
                Reason(POSIXError(code))
            } else {
                .other(error.description)
            }
        self.init(operation: .read, path: path, reason: reason)
    }
}
