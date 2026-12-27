import FP
import FPBracket
import Foundation

/// Returns `true` for a file that Core Audio cannot read, so that FFmpeg must decode it.
func needsFFmpeg(_ path: String) -> Bool {
    ["ape", "wv"].contains((path as NSString).pathExtension.lowercased())
}

/// Finds the FFmpeg program.
///
/// - Parameters:
///   - environment: The environment variables. The search starts in the folders of `PATH`.
///   - fallbackDirectories: More folders to search. The default is the folders of Homebrew, which
///     are not in the `PATH` of an app that is started from the Finder.
/// - Returns: The path of the program, or `nil` if it is not installed.
func findFFmpeg(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    fallbackDirectories: [String] = ["/opt/homebrew/bin", "/usr/local/bin"]
) -> String? {
    ((environment["PATH"] ?? "").split(separator: ":").map(String.init) + fallbackDirectories)
        .map { ($0 as NSString).appendingPathComponent("ffmpeg") }
        .first(where: isExecutableFile(at:))
}

/// Decodes a Monkey's Audio or WavPack file to a temporary FLAC file, which Core Audio can read.
///
/// The bracket gives the path of the FLAC file to its body, and deletes the file when the body
/// returns. The file has the fastest compression, because it exists only for a short time.
func decodedWithFFmpeg(_ source: String) -> Bracket<String, CueCutError> {
    BracketDo<CueCutError>()
        .bind { Bracket.fromAcquire { locateFFmpeg(for: source) } }
        .bind { _ in temporaryDirectory(prefix: "files-cut").mapError(CueCutError.fileSystem) }
        .bind { ffmpeg, directory in
            Bracket.fromAcquire { runFFmpeg(ffmpeg, decoding: source, into: directory) }
        }
        .map { _, _, decoded in decoded }
}

/// Finds the FFmpeg program, or fails with an error that names the audio file.
private func locateFFmpeg(for source: String) -> Result<String, CueCutError> {
    .fromOptional(findFFmpeg(), error: .ffmpegNotFound(source))
}

/// Runs FFmpeg and returns the path of the FLAC file that it wrote.
///
/// FFmpeg can continue after an error and leave out a part of the audio. A message is therefore a
/// failure, also if the program ends without an error.
private func runFFmpeg(_ ffmpeg: String, decoding source: String, into directory: String)
    -> Result<String, CueCutError>
{
    let output = (directory as NSString).appendingPathComponent("decoded.flac")
    let errors = Pipe()
    let process = ffmpegProcess(ffmpeg, input: source, output: output, errors: errors)
    return Result { try process.run() }
        .mapError { CueCutError.ffmpegFailed(path: source, reason: $0.localizedDescription) }
        .map { waitForExit(process, errors: errors) }
        .flatMap { message in
            guard process.terminationStatus == 0, message.isEmpty else {
                let status = "it ended with the status \(process.terminationStatus)"
                return .failure(
                    .ffmpegFailed(path: source, reason: message.isEmpty ? status : message))
            }
            return .success(output)
        }
}

/// Makes the process that decodes one file. The process writes its messages to `errors`.
private func ffmpegProcess(_ ffmpeg: String, input: String, output: String, errors: Pipe)
    -> Process
{
    let process = Process()
    process.executableURL = URL(fileURLWithPath: ffmpeg)
    // Without `-err_detect`, FFmpeg accepts audio with a wrong checksum and prints nothing. With
    // `-xerror`, it stops at the first error.
    //
    // Without the prefix "file:", it reads a name such as "pipe:x" as a protocol
    process.arguments = [
        "-nostdin", "-loglevel", "error", "-xerror", "-err_detect", "crccheck+explode",
        "-i", "file:\(URL(fileURLWithPath: input).path(percentEncoded: false))",
        "-map", "0:a:0", "-c:a", "flac", "-compression_level", "0", "file:\(output)",
    ]
    process.standardError = errors
    process.standardOutput = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    return process
}

/// Waits for a process to end and returns the messages that it wrote.
///
/// This reads all messages before it waits. If nobody reads them, the pipe becomes full and the
/// process never ends.
private func waitForExit(_ process: Process, errors: Pipe) -> String {
    let message = errors.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: message, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}
