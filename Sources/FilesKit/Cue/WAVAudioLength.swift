import FP
import FPBracket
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
    let withFile = openForReading(path)
    return withFile { file in
        audioEnd(in: file).map { end in
            guard let end, let size = file.size() else {
                return true
            }
            return end <= size
        }
    }
}

/// Returns the offset at which the audio of a WAV file ends, or `nil` if the header does not give it.
private func audioEnd(in file: OpenFile) -> Result<Int?, FileSystemError> {
    file.readData(count: 12).flatMap { header in
        guard header.starts(with: Data("RIFF".utf8)), header.dropFirst(8) == Data("WAVE".utf8)
        else {
            return .success(nil)
        }
        return audioEnd(in: file, afterChunksFrom: header.count)
    }
}

/// Goes from one chunk of a WAV file to the next, until it finds the audio.
private func audioEnd(in file: OpenFile, afterChunksFrom start: Int) -> Result<
    Int?, FileSystemError
> {
    var offset = start
    while true {
        let next = file.seek(to: offset).flatMap { file.readData(count: 8) }
        guard case .success(let header) = next else {
            return next.map { _ in nil }
        }
        // If there is no audio, Core Audio reports the error
        guard header.count == 8 else {
            return .success(nil)
        }
        let content = offset + header.count
        let length = header.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        if header.starts(with: Data("data".utf8)) {
            return .success(length < unknownLength ? content + length : nil)
        }
        // A chunk with an odd length has one more byte
        offset = content + length + length % 2
    }
}
