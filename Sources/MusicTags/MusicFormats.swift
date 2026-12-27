import Bytes
import BytesReader
import FP

extension TagFormat<MusicTags> {
    /// FLAC files.
    static let flac = TagFormat(
        fileExtensions: ["flac"],
        recognizes: { $0.starts(with: FLAC.marker) },
        read: FLAC.tags(in:))

    /// Ogg files with Vorbis, Opus or FLAC audio.
    static let ogg = TagFormat(
        fileExtensions: ["ogg", "oga", "opus"],
        recognizes: { $0.starts(with: Ogg.marker) },
        read: Ogg.tags(in:))

    /// WAV files. An ID3 tag comes before the values of the `INFO` list.
    static let wav = TagFormat(
        fileExtensions: ["wav"],
        recognizes: { $0.name(at: 0) == "RIFF" && $0.name(at: 8) == "WAVE" },
        read: { file in
            file.form()
                .flatMap { form in form.chunks(layout: .riff) }
                .flatMap { chunks in
                    id3Tags(in: chunks).orIfEmpty { RIFFInfo.tags(in: chunks) }
                }
        })

    /// AIFF files, which store an ID3 tag in a chunk.
    static let aiff = TagFormat(
        fileExtensions: ["aif", "aiff", "aifc"],
        recognizes: { start in
            start.name(at: 0) == "FORM" && ["AIFF", "AIFC"].contains(start.name(at: 8))
        },
        read: { file in
            file.form()
                .flatMap { form in form.chunks(layout: .iff) }
                .flatMap(id3Tags)
        })

    /// MP4 files that contain only audio.
    static let m4a = TagFormat(
        fileExtensions: ["m4a", "m4b"],
        recognizes: { $0.name(at: 4) == "ftyp" },
        read: M4A.tags(in:))

    /// Monkey's Audio and WavPack files. An APE tag comes before an ID3v1 tag.
    static let ape = TagFormat(
        fileExtensions: ["ape", "wv"],
        recognizes: { ["MAC ", "wvpk"].contains($0.name(at: 0)) },
        read: { file in APE.tags(in: file).orIfEmpty { ID3v1.tags(in: file) } })

    /// Windows Media Audio files.
    static let wma = TagFormat(
        fileExtensions: ["wma"],
        recognizes: { $0.starts(with: ASF.marker) },
        read: ASF.tags(in:))

    /// MP3 files.
    ///
    /// An MP3 file has no header. It starts with an ID3v2 tag or with the audio, whose first eleven
    /// bits are set.
    static let mp3 = TagFormat(
        fileExtensions: ["mp3"],
        recognizes: { start in
            start.starts(with: ID3v2.marker)
                || start.integer(UInt16.self, at: 0, order: .bigEndian).map { $0 >= 0xFFE0 } == true
        },
        read: { file in
            id3AtStart(of: file).match(
                { id3 in
                    // Some programs write an ID3v2 tag before the start of a FLAC file
                    flacTags(in: file, from: id3.size)
                        .orIfEmpty { .success(id3.tags) }
                        .orIfEmpty { ID3v1.tags(in: file) }
                },
                { error in
                    // Damage at the start does not change the tag at the end
                    guard error == .damaged else {
                        return .failure(error)
                    }
                    return ID3v1.tags(in: file).orIfEmpty { .failure(error) }
                })
        })

    /// Reads the tags in the first chunk that contains an ID3 tag.
    ///
    /// The name of the chunk is uppercase in AIFF files and lowercase in WAV files, but some
    /// programs do not follow this rule.
    private static func id3Tags(in chunks: [Chunk]) -> Result<MusicTags, ByteReaderError> {
        chunks.first { $0.name.text.uppercased() == "ID3 " }
            .map { ID3v2.read($0.content).map(\.tags) } ?? .success(MusicTags())
    }

    /// Reads the ID3v2 tag at the start of a file. The size is zero if the file has none.
    private static func id3AtStart(of file: ByteSection) -> Result<ID3v2.Tag, ByteReaderError> {
        file.decode(at: 0, upTo: ID3v2.marker.count) { $0.starts(with: ID3v2.marker) }
            .flatMap { hasTag in hasTag ? ID3v2.read(file) : .success(ID3v2.Tag()) }
    }

    /// Reads the tags of a FLAC file that starts at `offset`, or returns no tags for other audio.
    private static func flacTags(in file: ByteSection, from offset: Int) -> Result<
        MusicTags, ByteReaderError
    > {
        file.section(from: min(offset, file.size))
            .bind { sound in
                sound.decode(at: 0, upTo: FLAC.marker.count) { $0.starts(with: FLAC.marker) }
            }
            .flatMap { sound, isFLAC in
                isFLAC ? FLAC.tags(in: sound) : .success(MusicTags())
            }
    }
}
