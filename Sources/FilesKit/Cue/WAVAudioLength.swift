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
        ByteSection(reader).form()
            .flatMap { form in form.chunks(layout: .riff) { $0.name == "data" } }
            .flatMap(hasAllAudio(in:))
    }
    .mapError { FileSystemError($0, path: path) }
}

/// Finds out whether the last chunk of a list has all the audio that the header describes.
///
/// - Parameter chunks: The chunks of a WAV file up to its audio. A list without audio passes, because
///   Core Audio reports that error.
private func hasAllAudio(in chunks: [Chunk]) -> Result<Bool, ByteReaderError> {
    guard let audio = chunks.last, audio.name == "data" else {
        return .success(true)
    }
    return statedLength(of: audio, in: chunks).map { length in
        length.map { $0 <= audio.content.size } ?? true
    }
}

/// Returns the length of the audio in bytes, or `nil` if the header does not give it.
///
/// The length of more than 4 GB does not fit in the header of the audio. The formats RF64 and BW64
/// therefore have the chunk `ds64`, with the length of the file and then the length of the audio.
private func statedLength(of audio: Chunk, in chunks: [Chunk]) -> Result<Int?, ByteReaderError> {
    if let length = audio.statedSize, length < unknownLength {
        return .success(length)
    }
    guard let lengths = chunks.first(where: { $0.name == "ds64" })?.content else {
        return .success(nil)
    }
    // A program that does not know the length can write the largest number, which is not an `Int`
    return lengths.integer(UInt64.self, at: 8, order: .littleEndian).map(Int.init(exactly:))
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
