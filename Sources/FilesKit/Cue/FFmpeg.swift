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
            Bracket.fromAcquire { decode(source, with: ffmpeg, into: directory) }
        }
        .map { _, _, decoded in decoded }
}

/// Finds the FFmpeg program, or fails with an error that names the audio file.
private func locateFFmpeg(for source: String) -> Result<String, CueCutError> {
    .fromOptional(findFFmpeg(), error: .ffmpegNotFound(source))
}

/// Decodes a file into a folder and returns the path of the FLAC file.
///
/// FFmpeg writes at most 24 bits to a FLAC file, and lowers other audio to 24 bits. This makes sure
/// that the FLAC file has exactly the samples of the source. A comparison of the bit depths is not
/// sufficient, because a source with 32 bits can contain audio with only 24 bits.
private func decode(_ source: String, with ffmpeg: String, into directory: String)
    -> Result<String, CueCutError>
{
    let path = { (name: String) in (directory as NSString).appendingPathComponent(name) }
    let decoded = path("decoded.flac")
    // Without `-err_detect`, FFmpeg accepts audio with a wrong checksum and prints nothing
    let input = ["-err_detect", "crccheck+explode", "-i", fileArgument(source), "-map", "0:a:0"]
    let toFLAC = ["-c:a", "flac", "-compression_level", "0", fileArgument(decoded)]
    return runFFmpeg(
        ffmpeg,
        input + toFLAC + ["-map", "0:a:0"] + checksumArguments(path("source.md5")),
        source: source
    )
    .flatMap { _ in
        runFFmpeg(
            ffmpeg, ["-i", fileArgument(decoded)] + checksumArguments(path("decoded.md5")),
            source: source)
    }
    .flatMap { _ in
        fileContents(at: path("source.md5"))
            .flatMap { expected in
                fileContents(at: path("decoded.md5")).map { $0 == expected }
            }
            .mapError(CueCutError.fileSystem)
    }
    .flatMap { isExact in isExact ? .success(decoded) : .failure(.unsupportedAudio(source)) }
}

/// The arguments that write a checksum of all samples to a file.
private func checksumArguments(_ output: String) -> [String] {
    ["-c:a", "pcm_s32le", "-f", "md5", fileArgument(output)]
}

/// The argument for a file. Without the prefix "file:", FFmpeg reads a name such as "pipe:x" as a
/// protocol.
private func fileArgument(_ path: String) -> String {
    "file:\(URL(fileURLWithPath: path).path(percentEncoded: false))"
}

/// Runs FFmpeg and waits until it ends.
///
/// FFmpeg can continue after an error and leave out a part of the audio. A message is therefore a
/// failure, also if the program ends without an error. With `-xerror`, it stops at the first error.
///
/// - Parameters:
///   - ffmpeg: The path of the program.
///   - arguments: The arguments for the input and the output.
///   - source: The path of the audio file, for the errors.
private func runFFmpeg(_ ffmpeg: String, _ arguments: [String], source: String)
    -> Result<Void, CueCutError>
{
    let errors = Pipe()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: ffmpeg)
    process.arguments = ["-nostdin", "-loglevel", "error", "-xerror"] + arguments
    process.standardError = errors
    process.standardOutput = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    return Result { try OngoingWork.shared.start(process) }
        .mapError { CueCutError.ffmpegFailed(path: source, reason: $0.localizedDescription) }
        .map { waitForExit(process, errors: errors) }
        .flatMap { message in
            guard process.terminationStatus == 0, message.isEmpty else {
                let status = "it ended with the status \(process.terminationStatus)"
                return .failure(
                    .ffmpegFailed(path: source, reason: message.isEmpty ? status : message))
            }
            return .success(())
        }
}

/// Waits for a process to end and returns the messages that it wrote.
///
/// This reads all messages before it waits. If nobody reads them, the pipe becomes full and the
/// process never ends.
private func waitForExit(_ process: Process, errors: Pipe) -> String {
    let message = errors.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    OngoingWork.shared.didEnd(process)
    return String(decoding: message, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}
