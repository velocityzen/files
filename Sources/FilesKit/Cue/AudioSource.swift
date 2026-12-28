import FP
import FileType
import Foundation

/// An audio file that contains the tracks of a cue sheet.
struct AudioSource: Sendable, Equatable {
    /// The types of the supported audio files, in the order in which a search tries them.
    private static let types: [FileTypeExtension] = [.flac, .wav, .aif, .ape, .wv]
    /// The extensions of the supported audio files, in the order in which a search tries them.
    static let extensions = types.flatMap(\.fileExtensions)

    /// The path of the audio file.
    let path: String
    /// The extension of the tracks that are cut from this file.
    ///
    /// Tracks from FLAC, WAV and AIFF files keep the format. Tracks from Monkey's Audio and WavPack
    /// files become FLAC files.
    let outputExtension: String

    /// Finds the audio file that a `FILE` line of a cue sheet names.
    ///
    /// - Parameters:
    ///   - name: The name in the `FILE` line.
    ///   - cuePath: The path of the cue sheet. The search starts in its folder.
    ///   - isOnlyFile: Pass `true` if the sheet has only one `FILE` line. The audio file can then
    ///     also have the name of the cue sheet.
    /// - Returns: The audio file, or an error if it is missing or not supported.
    static func resolve(_ name: String, cuePath: String, isOnlyFile: Bool) -> Result<
        AudioSource, CueSheetError
    > {
        // The renamed paths are lazy, because they are necessary only if no exact path exists
        let candidates = candidates(for: name, cuePath: cuePath, isOnlyFile: isOnlyFile)
        let found =
            candidates.exact.first(where: regularFileExists(at:))
            ?? candidates.renamed.first(where: regularFileExists(at:))
        return Result.fromOptional(found, error: CueSheetError.missingAudioFile(name))
            .flatMap(make)
    }

    /// Makes a source for the audio file at a path. Fails if its format is not supported.
    static func make(path: String) -> Result<AudioSource, CueSheetError> {
        Result.fromOptional(outputExtension(forSource: path), error: .unsupportedFormat(path))
            .map { AudioSource(path: path, outputExtension: $0) }
    }

    /// Returns the type of an audio file, or `nil` if it is not known.
    ///
    /// The content of the file decides, and not its extension. If the content has no known type, or
    /// if the system cannot read it, the extension decides. A cut of such a file then fails with the
    /// exact reason.
    static func type(of path: String) -> FileTypeExtension? {
        fileType(at: path).match({ $0 }, { _ in nil })
            ?? FileType.all(forFileExtension: (path as NSString).pathExtension).first?.type
    }

    /// Returns the extension of the tracks for a source, or `nil` if it is not supported.
    private static func outputExtension(forSource path: String) -> String? {
        switch type(of: path) {
            case .flac, .ape, .wv: "flac"
            case .wav: "wav"
            case .aif:
                // An AIFF file can keep any of its usual extensions
                [(path as NSString).pathExtension.lowercased()]
                    .first(where: FileTypeExtension.aif.fileExtensions.contains) ?? "aiff"
            default: nil
        }
    }

    /// Returns the paths at which the audio file can be. The best match comes first.
    ///
    /// People often convert the audio file after they make the cue sheet, so the same name with a
    /// different audio extension also counts. Cue sheets from Windows can contain backslashes and
    /// absolute paths, so the search also tries the last part of the path alone.
    private static func candidates(for name: String, cuePath: String, isOnlyFile: Bool)
        -> (exact: [String], renamed: some Sequence<String>)
    {
        let directory = cuePath.parentPath
        let name = name.replacing("\\", with: "/")
        let named =
            (name.hasPrefix("/") ? [] : [name]) + [(name as NSString).lastPathComponent]
        let cueNamed =
            isOnlyFile
            ? [((cuePath as NSString).lastPathComponent as NSString).deletingPathExtension] : []

        let exact = named.map { (directory as NSString).appendingPathComponent($0) }
        let renamed = (named + cueNamed).lazy
            .map { ((directory as NSString).appendingPathComponent($0) as NSString) }
            .flatMap { path in
                extensions.lazy.map { "\(path.deletingPathExtension).\($0)" }
            }
        return (exact, renamed)
    }
}
