#if canImport(AVFoundation)
import AVFoundation
import FP
import FPBracket
import FileType
import Foundation

/// The number of sample frames to copy at a time.
private let chunkFrames: AVAudioFrameCount = 65_536

/// Tracks that follow one another and are in the same audio file. The file is opened only once.
private struct SourceGroup {
    /// The path of the audio file.
    let source: String
    var tracks: [CueTrack]
}

/// The folder for the new tracks, and the rules for the files in it.
private struct CutTarget {
    /// The path of the folder.
    let directory: String
    /// A Boolean value that indicates whether a track can replace an existing file.
    let overwrite: Bool
    /// The audio files from which tracks are cut. A track never replaces one.
    let sources: Set<ItemIdentity>
    /// The tracks that this cut wrote. A later track never replaces one.
    var written: Set<ItemIdentity> = []
}

/// Cuts tracks from their audio files and writes each one to a new file.
///
/// The samples do not change, and each track keeps the bit depth of its audio file. FLAC tracks
/// also get tags. Tracks from Monkey's Audio and WavPack files become FLAC files, and this needs
/// FFmpeg.
///
/// ```swift
/// let plan = CueSheet.load(from: cuePath).flatMap { $0.sheet.plan(cuePath: cuePath) }
/// if case .success(let tracks) = plan {
///     for await result in cutTracks(tracks, to: "Tracks") {
///         print(result)
///     }
/// }
/// ```
///
/// If a cut fails, there is no incomplete file at the path of the track. The other tracks are still
/// cut. To stop early, cancel the task that reads the stream, or stop reading it. The cut then ends
/// after the current track.
///
/// - Parameters:
///   - tracks: The tracks to cut. Use ``CueSheet/plan(cuePath:)`` to get them.
///   - outputDirectory: The path of the folder for the new files. It is created if necessary.
///   - overwrite: Pass `true` to replace files that already exist.
/// - Returns: A stream that gives one result for each track, in the order of the tracks.
public func cutTracks(
    _ tracks: [CueTrack],
    to outputDirectory: String,
    overwrite: Bool = false
) -> AsyncStream<CueTrackResult> {
    let target = CutTarget(
        directory: outputDirectory, overwrite: overwrite,
        sources: Set(tracks.compactMap { resolvedIdentity(at: $0.source) }))

    return AsyncStream { continuation in
        let task = Task.detached {
            createDirectory(at: outputDirectory)
                .map { removeAbandonedFiles(in: outputDirectory) }
                .mapError(CueCutError.fileSystem)
                .match(
                    { _ in cutGroups(groupedBySource(tracks), to: target, continuation) },
                    { fail(tracks, with: $0, continuation) }
                )
            continuation.finish()
        }
        // If nobody reads the stream any more, the cut must stop
        continuation.onTermination = { termination in
            if case .cancelled = termination {
                task.cancel()
            }
        }
    }
}

/// Groups tracks that follow one another and are in the same audio file.
private func groupedBySource(_ tracks: [CueTrack]) -> [SourceGroup] {
    tracks.reduce(into: []) { groups, track in
        if groups.last?.source == track.source {
            groups[groups.count - 1].tracks.append(track)
        } else {
            groups.append(SourceGroup(source: track.source, tracks: [track]))
        }
    }
}

/// Cuts the tracks of each group. If an audio file cannot be opened, all its tracks fail.
private func cutGroups(
    _ groups: [SourceGroup],
    to target: CutTarget,
    _ continuation: AsyncStream<CueTrackResult>.Continuation
) {
    var target = target
    for group in groups where !Task.isCancelled {
        let withSource = openSource(group.source)
        withSource { cut(group.tracks, from: $0, to: &target, continuation) }
            .match({ _ in }, { fail(group.tracks, with: $0, continuation) })
    }
}

/// Cuts tracks from an open audio file and reports each result.
private func cut(
    _ tracks: [CueTrack],
    from source: OpenSource,
    to target: inout CutTarget,
    _ continuation: AsyncStream<CueTrackResult>.Continuation
) -> Result<Void, CueCutError> {
    for track in tracks where !Task.isCancelled {
        let result = cutTrack(track, from: source, to: target)
        if case .success(let output) = result, let identity = itemIdentity(at: output.path) {
            target.written.insert(identity)
        }
        continuation.yield(result.mapError { CueTrackError(track: track, error: $0) })
    }
    return .success(())
}

/// Reports the same error for several tracks.
private func fail(
    _ tracks: [CueTrack],
    with error: CueCutError,
    _ continuation: AsyncStream<CueTrackResult>.Continuation
) {
    for track in tracks {
        continuation.failure(CueTrackError(track: track, error: error))
    }
}

/// Cuts one track from an open audio file.
private func cutTrack(_ track: CueTrack, from source: OpenSource, to target: CutTarget)
    -> Result<CueTrackOutput, CueCutError>
{
    let destination = URL(fileURLWithPath: target.directory).appending(path: track.fileName)
        .path(percentEncoded: false)
    return checkDestination(destination, in: target)
        .flatMap { _ in frameRange(of: track, in: source.file) }
        .bind { range in
            writeTrack(
                range, from: source, tags: track.tags, to: destination, overwrite: target.overwrite)
        }
        .map { range, _ in
            CueTrackOutput(
                track: track, path: destination, frames: range.upperBound - range.lowerBound)
        }
}

/// Makes sure that a track can be written to a path.
///
/// Two different names can belong to one item. For example, a Mac volume usually sees `Straße` and
/// `STRASSE` as the same name. This therefore compares the items and not their names.
private func checkDestination(_ destination: String, in target: CutTarget) -> Result<
    Void, CueCutError
> {
    if let identity = resolvedIdentity(at: destination), target.sources.contains(identity) {
        return .failure(.outputIsSource(destination))
    }
    guard let kind = itemKind(at: destination) else {
        return .success(())
    }
    guard target.overwrite else {
        return .failure(.outputExists(destination))
    }
    guard kind == .file else {
        return .failure(.outputIsNotFile(destination))
    }
    let isWritten = itemIdentity(at: destination).map(target.written.contains) ?? false
    return isWritten ? .failure(.outputIsTrack(destination)) : .success(())
}

/// Returns the sample frames of a track. A track that is too long ends at the end of the file.
private func frameRange(of track: CueTrack, in file: AVAudioFile) -> Result<
    Range<AVAudioFramePosition>, CueCutError
> {
    let sampleRate = file.fileFormat.sampleRate
    let start = track.start.samples(atSampleRate: sampleRate)
    let end = min(track.end?.samples(atSampleRate: sampleRate) ?? file.length, file.length)
    return start < end ? .success(start..<end) : .failure(.startPastEnd(track: track.number))
}

/// Writes a track with its tags.
///
/// The track is first written to a temporary file beside the destination. It moves to the
/// destination only when it is complete, so a cut that fails does not change an existing file.
private func writeTrack(
    _ range: Range<AVAudioFramePosition>,
    from source: OpenSource,
    tags: AudioTags,
    to destination: String,
    overwrite: Bool
) -> Result<Void, CueCutError> {
    let withTemporaryFile = temporaryFile(nextTo: destination).mapError(CueCutError.fileSystem)
    return withTemporaryFile { temporary in
        writeAudio(range, from: source, to: temporary)
            .flatMap { _ in tag(temporary, with: tags) }
            .flatMap { _ in moveIntoPlace(temporary, destination, overwrite: overwrite) }
    }
}

/// Writes the samples of a track to a new audio file.
private func writeAudio(
    _ range: Range<AVAudioFramePosition>,
    from source: OpenSource,
    to path: String
) -> Result<Void, CueCutError> {
    let withOutput = audioOutput(
        at: path, settings: trackSettings(source, path: path), commonFormat: source.clientFormat)
    return withOutput { copyFrames(range, from: source, to: $0) }
}

/// Returns the settings of the encoder for a track. They keep the encoding of the source.
///
/// Some AIFF files store the last byte of each sample first. `AVAudioFile` can read such a file, but
/// it cannot write one. The tracks therefore get the usual order, which does not change the samples.
private func trackSettings(_ source: OpenSource, path: String) -> [String: Any] {
    let isAIFF = FileTypeExtension.aif.fileExtensions.contains(
        (path as NSString).pathExtension.lowercased())
    return source.file.fileFormat.settings
        .merging(isAIFF ? [AVLinearPCMIsBigEndianKey: true] : [:]) { $1 }
}

/// Copies a range of sample frames from one file to another.
///
/// `AVAudioFile` can read fewer frames than the request, also in the middle of a file. The loop
/// therefore counts the frames that were read, and ends only when the range is complete.
private func copyFrames(
    _ range: Range<AVAudioFramePosition>,
    from source: OpenSource,
    to output: AVAudioFile
) -> Result<Void, CueCutError> {
    source.file.framePosition = range.lowerBound
    return makePCMBuffer(
        for: source.file.processingFormat, capacity: chunkFrames, path: source.path
    )
    .flatMap { buffer in
        var position = range.lowerBound
        while position < range.upperBound {
            let request = min(AVAudioFramePosition(chunkFrames), range.upperBound - position)
            let copied = readFrames(AVAudioFrameCount(request), from: source, into: buffer)
                .flatMap { frames in writeFrames(buffer, to: output).map { frames } }
            guard case .success(let frames) = copied else {
                return copied.asUnit()
            }
            position += AVAudioFramePosition(frames)
        }
        return .success(())
    }
}

/// Writes the tags to a FLAC file. WAV and AIFF files do not get tags.
private func tag(_ path: String, with tags: AudioTags) -> Result<Void, CueCutError> {
    guard (path as NSString).pathExtension.lowercased() == "flac" else {
        return .success(())
    }
    return FLACTags.write(tags.vorbisComments, to: path).mapError(CueCutError.tags)
}

/// Moves a complete track from its temporary path to its destination.
///
/// Without `overwrite`, this fails if another program made a file there during the cut.
private func moveIntoPlace(_ temporary: String, _ destination: String, overwrite: Bool) -> Result<
    Void, CueCutError
> {
    let move = overwrite ? moveReplacingItem : moveItem
    return move(temporary, destination).mapError(CueCutError.fileSystem)
}

/// Returns the identity of the item at the path. This follows symbolic links.
private func resolvedIdentity(at path: String) -> ItemIdentity? {
    canonicalPath(path).flatMap(itemIdentity)
}
#endif
