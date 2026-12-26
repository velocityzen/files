import FP
import Foundation
import MediaBytes

extension TagFormat<MusicTags> {
    static let flac = TagFormat(
        fileExtensions: ["flac"],
        recognizes: { $0.starts(with: FLAC.marker) },
        read: FLAC.tags(in:))

    static let ogg = TagFormat(
        fileExtensions: ["ogg", "oga", "opus"],
        recognizes: { $0.starts(with: Ogg.marker) },
        read: Ogg.tags(in:))

    static let wav = TagFormat(
        fileExtensions: ["wav"],
        recognizes: { $0.name(at: 0) == "RIFF" && $0.name(at: 8) == "WAVE" },
        read: { file in
            file.form()
                .flatMap { form in form.chunks(.riff) }
                .flatMap { chunks in
                    id3Tags(in: chunks).orIfEmpty { RIFFInfo.tags(in: chunks) }
                }
        })

    static let aiff = TagFormat(
        fileExtensions: ["aif", "aiff", "aifc"],
        recognizes: { start in
            start.name(at: 0) == "FORM" && ["AIFF", "AIFC"].contains(start.name(at: 8))
        },
        read: { file in
            file.form()
                .flatMap { form in form.chunks(.iff) }
                .flatMap(id3Tags)
        })

    static let m4a = TagFormat(
        fileExtensions: ["m4a", "m4b"],
        recognizes: { $0.name(at: 4) == "ftyp" },
        read: M4A.tags(in:))

    /// Monkey's Audio and WavPack
    static let ape = TagFormat(
        fileExtensions: ["ape", "wv"],
        recognizes: { ["MAC ", "wvpk"].contains($0.name(at: 0)) },
        read: { file in APE.tags(in: file).orIfEmpty { ID3v1.tags(in: file) } })

    static let wma = TagFormat(
        fileExtensions: ["wma"],
        recognizes: { $0.starts(with: ASF.marker) },
        read: ASF.tags(in:))

    /// Sound without a header, which starts with eleven set bits, or a tag before it
    static let mp3 = TagFormat(
        fileExtensions: ["mp3"],
        recognizes: { start in
            start.starts(with: ID3v2.marker)
                || start.integer(UInt16.self, at: 0, .big).map { $0 >= 0xFFE0 } == true
        },
        read: { file in
            id3AtStart(of: file).flatMap { id3 in
                // Some programs put this tag before the marker of a FLAC file
                flacTags(in: file, from: id3.size)
                    .orIfEmpty { .success(id3.tags) }
                    .orIfEmpty { ID3v1.tags(in: file) }
            }
        })

    /// The tags of the first chunk that holds ID3. Its name has capitals in AIFF and small
    /// letters in WAV, but not every program keeps to that.
    private static func id3Tags(in chunks: [Chunk]) -> Result<MusicTags, MediaTagsError> {
        chunks.first { $0.name.uppercased() == "ID3 " }
            .map { ID3v2.read($0.content).map(\.tags) } ?? .success(MusicTags())
    }

    private static func id3AtStart(of file: ByteSection) -> Result<ID3v2.Tag, MediaTagsError> {
        file.read(at: 0, upTo: ID3v2.marker.count)
            .flatMap { $0 == ID3v2.marker ? ID3v2.read(file) : .success(ID3v2.Tag()) }
    }

    private static func flacTags(in file: ByteSection, from offset: Int) -> Result<
        MusicTags, MediaTagsError
    > {
        file.section(from: min(offset, file.size))
            .bind { sound in sound.read(at: 0, upTo: FLAC.marker.count) }
            .flatMap { sound, start in
                start == FLAC.marker ? FLAC.tags(in: sound) : .success(MusicTags())
            }
    }
}
