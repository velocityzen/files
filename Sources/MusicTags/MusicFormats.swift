import Bytes
import BytesReader
import FP
import FileType

extension TagFormat<MusicTags> {
    /// FLAC files.
    static let flac = TagFormat(
        types: [.flac],
        // Some old programs write an ID3v1 tag at the end
        read: withID3 { file in FLAC.tags(in: file).orIfEmpty { ID3v1.tags(in: file) } })

    /// Ogg files with Vorbis audio.
    static let vorbis = TagFormat(
        types: [.ogg],
        read: withID3 { file in Ogg.tags(in: file, .vorbis) })

    /// Ogg files with Opus audio.
    static let opus = TagFormat(
        types: [.opus],
        read: withID3 { file in Ogg.tags(in: file, .opus) })

    /// Ogg files with FLAC audio.
    static let oggFLAC = TagFormat(
        types: [.oga],
        read: withID3 { file in Ogg.tags(in: file, .flac) })

    /// Ogg files that start with another stream, such as a video. They can contain audio too.
    static let ogx = TagFormat(
        types: [.ogx, .ogv, .ogm],
        readIfSupported: Ogg.tagsOfFirstAudio)

    /// WAV files. An ID3 tag comes before the values of the `INFO` list.
    static let wav = TagFormat(
        types: [.wav],
        read: withID3 { file in
            file.form()
                .flatMap { form in form.chunks(layout: .riff) }
                .flatMap { chunks in
                    id3Tags(in: chunks).orIfEmpty { RIFFInfo.tags(in: chunks) }
                }
        })

    /// AIFF files. An ID3 tag in a chunk comes before the chunks with text.
    static let aiff = TagFormat(
        types: [.aif],
        read: withID3 { file in
            file.form()
                .flatMap { form in form.chunks(layout: .iff) }
                .flatMap { chunks in
                    id3Tags(in: chunks).orIfEmpty { AIFFTexts.tags(in: chunks) }
                }
        })

    /// MP4 files that contain only audio.
    static let m4a = TagFormat(
        types: Movie.types,
        read: withID3(M4A.tags))

    /// Monkey's Audio and WavPack files.
    static let ape = TagFormat(
        types: [.ape, .wv],
        read: withID3(tagsAtEnd))

    /// Windows Media files. Music and videos have the same tags.
    ///
    /// If FileType does not find audio or video in a file, for example because the file is damaged,
    /// the type is that of the container, ASF.
    static let wma = TagFormat(
        types: [.wma, .wmv, .asf],
        read: withID3(ASF.tags))

    /// MP3 files, and other MPEG audio without a container.
    ///
    /// Such a file has no header of its own. Its tags are ID3 tags, or an APE tag at the end.
    static let mp3 = TagFormat(
        types: [.mp3, .mp2, .mp1, .aac],
        read: { file in id3Tags(of: file) { _ in .success(MusicTags()) } })

    /// Returns a function that also reads the ID3 tags of a file with an ID3v2 tag at its start.
    ///
    /// Some programs write such a tag before the start of a file, most often a FLAC file. FileType
    /// skips the tag and gives the type of the file after it.
    ///
    /// - Parameter read: Reads the tags that the format has. These tags come first.
    private static func withID3(
        _ read: @escaping @Sendable (ByteSection) -> Result<MusicTags, ByteReaderError>
    ) -> @Sendable (ByteSection) -> Result<MusicTags, ByteReaderError> {
        { file in
            startsWithID3(file).flatMap { hasTag in
                hasTag ? id3Tags(of: file, after: read) : read(file)
            }
        }
    }

    /// Reads the tags of the content of a file, and those before and after it.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - read: Reads the tags of the content after the ID3v2 tags. These tags come first.
    private static func id3Tags(
        of file: ByteSection, after read: (ByteSection) -> Result<MusicTags, ByteReaderError>
    ) -> Result<MusicTags, ByteReaderError> {
        contentAfterID3(file)
            .match(
                { content, tags in
                    read(content)
                        .orIfEmpty { .success(tags) }
                        .orIfEmpty { tagsAtEnd(of: file) }
                },
                // Damage at the start does not change the tags at the end
                { error in after(error) { tagsAtEnd(of: file) } })
    }

    /// Reads the ID3v2 tags at the start of a file. Some programs add a second tag.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - tags: The tags that were found before this part of the file.
    ///   - count: The maximum number of tags to read. FileType does not skip more than 16.
    /// - Returns: The content after the tags, and the first tags that are not empty.
    private static func contentAfterID3(
        _ file: ByteSection, _ tags: MusicTags = MusicTags(), atMost count: Int = 16
    ) -> Result<(content: ByteSection, tags: MusicTags), ByteReaderError> {
        startsWithID3(file).flatMap { hasTag in
            guard hasTag, count > 0 else {
                return .success((file, tags))
            }
            return ID3v2.read(file).flatMap { id3 in
                file.section(from: min(id3.size, file.size)).flatMap { content in
                    contentAfterID3(
                        content, tags == MusicTags() ? id3.tags : tags, atMost: count - 1)
                }
            }
        }
    }

    /// Returns `true` if a file starts with an ID3v2 tag.
    private static func startsWithID3(_ file: ByteSection) -> Result<Bool, ByteReaderError> {
        file.decode(at: 0, upTo: ID3v2.marker.count) { $0.starts(with: ID3v2.marker) }
    }

    /// Reads the tags at the end of a file. An APE tag comes before an ID3v1 tag.
    ///
    /// Monkey's Audio and WavPack files have an APE tag, and some programs also write one to MP3
    /// files.
    private static func tagsAtEnd(of file: ByteSection) -> Result<MusicTags, ByteReaderError> {
        APE.tags(in: file).match(
            { tags in Result.success(tags).orIfEmpty { ID3v1.tags(in: file) } },
            { error in after(error) { ID3v1.tags(in: file) } })
    }

    /// Reads the tags from another place in the file if the first place is damaged.
    ///
    /// - Parameters:
    ///   - error: The error of the first place. It is the result if the other place has no tags.
    ///   - other: Reads the tags from the other place.
    private static func after(
        _ error: ByteReaderError, _ other: () -> Result<MusicTags, ByteReaderError>
    ) -> Result<MusicTags, ByteReaderError> {
        error == .damaged ? other().orIfEmpty { .failure(error) } : .failure(error)
    }

    /// Reads the tags in the first chunk that contains an ID3 tag.
    ///
    /// The name of the chunk is uppercase in AIFF files and lowercase in WAV files, but some
    /// programs do not follow this rule.
    private static func id3Tags(in chunks: [Chunk]) -> Result<MusicTags, ByteReaderError> {
        chunks.first { $0.name.text.uppercased() == "ID3 " }
            .map { ID3v2.read($0.content).map(\.tags) } ?? .success(MusicTags())
    }
}
