import FP
import Foundation

/// A track with its place in an audio file, before it has a file name.
private struct TrackSpan {
    let track: CueSheet.Track
    let source: AudioSource
    let start: CueTime
    /// The end of the track, or `nil` if it continues to the end of the audio file.
    let end: CueTime?
}

extension CueSheet {
    /// Finds the audio file, the range, the file name and the tags of each track.
    ///
    /// A track starts at its `INDEX 01` and ends where the next track of the same audio file
    /// starts. The pause before a track is therefore at the end of the previous track. The first
    /// track starts at the beginning of the audio file, so that no audio is lost.
    ///
    /// This function writes nothing. Pass the result to `cutTracks(_:to:overwrite:)`.
    ///
    /// - Parameter cuePath: The path of the cue sheet. The audio files must be in its folder.
    /// - Returns: The tracks, or an error if a track has no start or an audio file is missing.
    public func plan(cuePath: String) -> Result<[CueTrack], CueSheetError> {
        guard !tracks.isEmpty else {
            return .failure(.noTracks)
        }
        // Many tracks use the same audio file, so remember the files that are already found
        var sources: [Int: AudioSource] = [:]
        func source(ofFile file: Int) -> Result<AudioSource, CueSheetError> {
            if let source = sources[file] {
                return .success(source)
            }
            return AudioSource.resolve(files[file], cuePath: cuePath, isOnlyFile: files.count == 1)
                .tap { sources[file] = $0 }
        }

        return Array(tracks.indices)
            .traverse { span(ofTrackAt: $0, source: source(ofFile:)) }
            .map(namedTracks)
    }

    /// Finds the place of a track in its audio file.
    private func span(
        ofTrackAt index: Int, source: (Int) -> Result<AudioSource, CueSheetError>
    ) -> Result<TrackSpan, CueSheetError> {
        let track = tracks[index]
        return Result.fromOptional(
            track.start, error: CueSheetError.missingStart(track: track.number)
        )
        .bind { start in source(start.file) }
        .bind { start, _ in end(ofTrackAt: index, startingAt: start) }
        .map { start, source, end in
            TrackSpan(
                track: track, source: source, start: startTime(ofTrackAt: index, start),
                end: end)
        }
    }

    /// Returns the time at which a track starts. The first track of a file starts at zero.
    private func startTime(ofTrackAt index: Int, _ start: Position) -> CueTime {
        let isFirstInFile = index == 0 || tracks[index - 1].start?.file != start.file
        return isFirstInFile ? .zero : start.time
    }

    /// Returns the time at which a track ends.
    ///
    /// - Returns: The start of the next track if it is in the same file, or else `nil`, which means
    ///   the end of the file.
    private func end(ofTrackAt index: Int, startingAt start: Position) -> Result<
        CueTime?, CueSheetError
    > {
        guard index + 1 < tracks.count, let next = tracks[index + 1].start,
            next.file == start.file
        else {
            return .success(nil)
        }
        return next.time > start.time
            ? .success(next.time) : .failure(.tracksOutOfOrder(track: tracks[index + 1].number))
    }

    /// Gives each track a file name that no other track has.
    private func namedTracks(_ spans: [TrackSpan]) -> [CueTrack] {
        let width = TrackFileName.numberWidth(tracks.map(\.number))
        let names = spans.map { fileName(of: $0, width: width) } |> TrackFileName.deduplicated
        return zip(spans, names).map(cueTrack)
    }

    /// Returns the file name of a track. It contains the artist only if the album has another one.
    private func fileName(of span: TrackSpan, width: Int) -> String {
        TrackFileName.make(
            number: span.track.number,
            width: width,
            performer: span.track.performer == performer ? nil : span.track.performer,
            title: span.track.title,
            extension: span.source.outputExtension
        )
    }

    private func cueTrack(_ span: TrackSpan, fileName: String) -> CueTrack {
        CueTrack(
            number: span.track.number, source: span.source.path, start: span.start,
            end: span.end, fileName: fileName, tags: tags(for: span.track))
    }

    /// Returns the tags of a track. Values that the track does not have come from the album.
    ///
    /// Some programs write `PERFORMER ""` for a track without a performer of its own, so a blank
    /// value is the same as no value.
    private func tags(for track: Track) -> AudioTags {
        AudioTags(
            title: track.title,
            artist: track.performer.flatMap(TrackFileName.nonBlank) ?? performer,
            album: title,
            albumArtist: performer,
            composer: track.songwriter.flatMap(TrackFileName.nonBlank) ?? songwriter,
            genre: genre,
            date: date,
            isrc: track.isrc,
            trackNumber: track.number,
            trackTotal: tracks.count,
            discNumber: discNumber,
            discTotal: totalDiscs
        )
    }
}
