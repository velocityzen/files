import Bytes
import BytesReader
import FP

/// Reads the tags of Ogg files.
///
/// An Ogg file is a sequence of pages. It stores packets of data and cuts each packet into parts
/// that fit in the pages. The first packet says how the audio is encoded, and the second packet
/// contains the tags.
enum Ogg {
    /// The first four bytes of each page.
    static let marker = Array("OggS".utf8)
    /// The length of the header of a page before the list of its segments, in bytes.
    private static let headerLength = 27
    /// The maximum number of segments in one page.
    private static let maximumSegments = 255

    /// The encoding of the audio.
    private enum Codec {
        case vorbis, opus, flac

        private static let vorbisMarker = [1] + Array("vorbis".utf8)
        private static let opusMarker = Array("OpusHead".utf8)
        private static let flacMarker = [0x7F] + Array("FLAC".utf8)

        /// Finds out which encoding the first bytes of the first packet name. The result is `nil`
        /// for an encoding that is not known.
        init?(_ start: RawSpan) {
            if start.starts(with: Self.vorbisMarker) {
                self = .vorbis
            } else if start.starts(with: Self.opusMarker) {
                self = .opus
            } else if start.starts(with: Self.flacMarker) {
                self = .flac
            } else {
                return nil
            }
        }
    }

    /// Reads the tags of a file.
    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        firstPages(in: file)
            .flatMap(packets)
            .flatMap { packets in
                .fromOptional(packets.count >= 2 ? (packets[0], packets[1]) : nil, error: .damaged)
            }
            .bind { sound, _ in sound.decode(at: 0, upTo: 8) { Codec($0) } }
            .flatMap { _, comments, codec in
                Result.success(codec).mapFound { codec in tags(in: comments, codec) }
            }
            .mapError(MediaTagsError.init)
            .flatMap { tags in .fromOptional(tags, error: .unsupportedFormat) }
    }

    /// Reads the tags in the second packet.
    private static func tags(in comments: ByteSection, _ codec: Codec) -> Result<
        MusicTags, ByteReaderError
    > {
        switch codec {
            // The packet starts with a 3 and "vorbis"
            case .vorbis: comments.section(from: 7).flatMap(VorbisComments.tags(in:))
            // The packet starts with "OpusTags"
            case .opus: comments.section(from: 8).flatMap(VorbisComments.tags(in:))
            case .flac: FLAC.tags(inBlocks: comments)
        }
    }

    // MARK: - Packets

    /// One page of a file.
    private struct Page {
        /// The number of the stream to which the page belongs. A file can contain several streams.
        let stream: UInt32
        /// The parts of packets in the page.
        let parts: [Part]
        /// The offset at which the page ends.
        let end: Int
    }

    /// The part of a packet that is in one page.
    private struct Part {
        let content: ByteSection
        /// A Boolean value that indicates whether the packet ends with this part. If it is `false`,
        /// the packet continues in the next page of the stream.
        let isEnd: Bool
    }

    /// Joins the parts in the pages of one stream to packets.
    private static func packets(of pages: [Page]) -> Result<[ByteSection], ByteReaderError> {
        pages.flatMap(\.parts)
            .split(after: \.isEnd)
            .traverse { parts in ByteSection.joined(parts.map(\.content)) }
    }

    /// Reads the pages of the first stream in a file, up to the end of its second packet.
    private static func firstPages(in file: ByteSection) -> Result<[Page], ByteReaderError> {
        unfold(from: (offset: 0, stream: UInt32?.none, packets: 2)) { offset, stream, packets in
            guard packets > 0 else {
                return .success(nil)
            }
            return page(in: file, at: offset).map { page in
                let stream = stream ?? page.stream
                let isOther = page.stream != stream
                let ended = isOther ? 0 : page.parts.count(where: \.isEnd)
                return (isOther ? nil : page, (page.end, stream, packets - ended))
            }
        }
        .map { $0.compact() }
    }

    /// Reads the header of the page at `offset`.
    private static func page(in file: ByteSection, at offset: Int) -> Result<
        Page, ByteReaderError
    > {
        file.decode(at: offset, upTo: headerLength + maximumSegments, fields)
            .flatMap { .fromOptional($0, error: .damaged) }
            .flatMap { stream, lengths in
                parts(in: file, from: offset + headerLength + lengths.count, lengths)
                    .map { parts in
                        let size = parts.reduce(0) { $0 + $1.content.size }
                        return Page(
                            stream: stream, parts: parts,
                            end: offset + headerLength + lengths.count + size)
                    }
            }
    }

    /// Decodes the header of a page.
    ///
    /// - Returns: The number of the stream and the length of each segment, or `nil` if the bytes
    ///   are not a valid header.
    private static func fields(of header: RawSpan) -> (stream: UInt32, lengths: [UInt8])? {
        guard header.starts(with: marker),
            let stream = header.integer(UInt32.self, at: 14, order: .littleEndian),
            let count = header.byte(at: headerLength - 1).map(Int.init)
        else {
            return nil
        }
        let lengths = header.extracting(droppingFirst: headerLength).extracting(first: count)
        return lengths.byteCount == count ? (stream, [UInt8](copying: lengths)) : nil
    }

    /// Joins the segments of a page to parts of packets.
    ///
    /// A packet continues after a segment of 255 bytes. A shorter segment is the last one of its
    /// packet.
    private static func parts(in file: ByteSection, from start: Int, _ lengths: [UInt8]) -> Result<
        [Part], ByteReaderError
    > {
        let sizes = lengths.split(after: { $0 < 255 }).map { segments in
            (length: segments.reduce(0) { $0 + Int($1) }, isEnd: segments.last != 255)
        }
        let starts = sizes.reduce(into: [start]) { $0.append($0[$0.count - 1] + $1.length) }
        return Array(zip(starts, sizes)).traverse { start, size in
            file.section(at: start, count: size.length)
                .map { Part(content: $0, isEnd: size.isEnd) }
        }
    }
}
