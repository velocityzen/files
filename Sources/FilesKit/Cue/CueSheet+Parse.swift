import FP
import Foundation

extension CueSheet {
    /// Parses the text of a cue sheet.
    ///
    /// Lines with commands that this library does not use are ignored. To read a cue sheet from a
    /// file, use ``load(from:encoding:)``.
    ///
    /// - Parameter text: The text of the cue sheet.
    /// - Returns: The cue sheet, or an error for the first line that is not valid.
    public static func parse(_ text: String) -> Result<CueSheet, CueSheetError> {
        numberedLines(text)
            .traverse { CueLine.parse($0.text, number: $0.number) }
            .map { $0.compact() }
            .flatMap(assemble)
    }

    /// Returns the lines that are not empty, without white space at both ends.
    ///
    /// Only CR and LF end a line. A title can contain other line separators of Unicode. For
    /// example, Latin-1 decodes the byte 0x85 to U+0085.
    ///
    /// - Returns: The lines with their numbers, counted from 1.
    private static func numberedLines(_ text: String) -> [(number: Int, text: Substring)] {
        text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }
            .enumerated()
            .map { ($0.offset + 1, $0.element.trimmingWhitespace()) }
            .filter { !$0.text.isEmpty }
    }

    /// Builds a cue sheet from its lines, and stops at the first line that is not valid.
    ///
    /// This changes one sheet in place. A new sheet for each line copies all previous tracks, which
    /// is slow for a long cue sheet.
    private static func assemble(_ lines: [CueLine]) -> Result<CueSheet, CueSheetError> {
        var sheet = CueSheet()
        return lines.traverse { sheet.apply($0) }.map { _ in sheet }
    }

    /// Applies one line to the sheet.
    mutating func apply(_ line: CueLine) -> Result<Void, CueSheetError> {
        switch line.command {
            case .file(let name): files.append(name)
            case .track(let number): return addTrack(number, line: line.number)
            case .index(let number, let time): return setIndex(number, to: time, line: line.number)
            case .title(let value): set(\.title, \.title, to: value)
            case .performer(let value): set(\.performer, \.performer, to: value)
            case .songwriter(let value): set(\.songwriter, \.songwriter, to: value)
            case .isrc(let value): setTrack(\.isrc, to: value)
            case .genre(let value): genre = value
            case .date(let value): date = value
            case .discNumber(let value): discNumber = value
            case .totalDiscs(let value): totalDiscs = value
        }
        return .success(())
    }

    /// Adds a track. Fails if there is no `FILE` line before it.
    private mutating func addTrack(_ number: Int, line: Int) -> Result<Void, CueSheetError> {
        guard !files.isEmpty else {
            return .failure(.trackOutsideFile(line: line))
        }
        tracks.append(Track(number: number))
        return .success(())
    }

    /// Sets an index of the last track. The position is in the last audio file.
    ///
    /// The indexes of one track can be in two audio files. This occurs if the pause before the
    /// track is at the end of the previous file.
    private mutating func setIndex(_ number: Int, to time: CueTime, line: Int) -> Result<
        Void, CueSheetError
    > {
        guard !tracks.isEmpty else {
            return .failure(.indexOutsideTrack(line: line))
        }
        let position = Position(file: files.count - 1, time: time)
        updateLastTrack { $0.indexes[number] = position }
        return .success(())
    }

    /// Sets a value of the album or of the last track.
    ///
    /// A value before the first `TRACK` line belongs to the album. A later value belongs to the
    /// last track, also if a `FILE` line is between them.
    private mutating func set(
        _ album: WritableKeyPath<CueSheet, String?>,
        _ track: WritableKeyPath<Track, String?>,
        to value: String
    ) {
        if tracks.isEmpty {
            self[keyPath: album] = value
        } else {
            setTrack(track, to: value)
        }
    }

    /// Sets a value of the last track. This ignores a value before the first `TRACK` line.
    private mutating func setTrack(_ field: WritableKeyPath<Track, String?>, to value: String) {
        updateLastTrack { $0[keyPath: field] = value }
    }

    /// Changes the last track in place, if there is one.
    private mutating func updateLastTrack(_ update: (inout Track) -> Void) {
        guard !tracks.isEmpty else {
            return
        }
        update(&tracks[tracks.count - 1])
    }
}
