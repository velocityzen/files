import Bytes
import BytesReader
import FP
import FileType
import Foundation

/// Reads the tags of Ogg files.
///
/// An Ogg file is a sequence of pages. It stores packets of data and cuts each packet into parts
/// that fit in the pages. The first packet says how the audio is encoded, and the second packet
/// contains the tags.
///
/// A file can contain several streams, for example video next to the audio. The tags are those of
/// the first stream with audio.
enum Ogg {
    /// The first four bytes of each page.
    private static let marker = Array("OggS".utf8)
    /// The length of the header of a page before the list of its segments, in bytes.
    private static let headerLength = 27
    /// The maximum number of segments in one page.
    private static let maximumSegments = 255
    /// The number of bytes from which FileType finds the encoding of a stream.
    private static let startLength = FileType.minimumPrefixBytes(for: [.ogg, .opus, .oga])

    /// The encoding of the audio.
    enum Codec {
        case vorbis, opus, flac
    }

    /// Reads the tags of a file.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - codec: The encoding of the audio, which the type of the file gives.
    static func tags(
        in file: ByteSection, _ codec: Codec
    ) -> Result<MusicTags, ByteReaderError> {
        firstPages(in: file)
            .flatMap(packets)
            .flatMap { packets in
                .fromOptional(packets.count >= 2 ? packets[1] : nil, error: .damaged)
            }
            .flatMap { comments in tags(inComments: comments, codec) }
    }

    /// Reads the tags in the second packet.
    private static func tags(
        inComments comments: ByteSection, _ codec: Codec
    ) -> Result<MusicTags, ByteReaderError> {
        switch codec {
            // The packet starts with a 3 and "vorbis"
            case .vorbis: comments.section(from: 7).flatMap(VorbisComments.tags(in:))
            // The packet starts with "OpusTags"
            case .opus: comments.section(from: 8).flatMap(VorbisComments.tags(in:))
            case .flac: FLAC.tags(in: comments, from: 0)
        }
    }

    // MARK: - Streams

    /// The start of a stream with audio.
    private struct Audio {
        let codec: Codec
        let offset: Int
    }

    /// Reads the tags of the first stream with audio, or returns `nil` if no stream has audio that
    /// this library can read.
    static func tagsOfFirstAudio(in file: ByteSection) -> Result<MusicTags?, ByteReaderError> {
        firstAudio(in: file).mapFound { audio in
            file.section(from: audio.offset).flatMap { tags(in: $0, audio.codec) }
        }
    }

    /// Finds the first stream with audio that this library can read.
    ///
    /// Each stream starts with a page that has only its first packet. These pages come before all
    /// other pages, so this does not go through the whole file.
    private static func firstAudio(in file: ByteSection) -> Result<Audio?, ByteReaderError> {
        unfold(from: 0, until: { $0 != nil }) { offset in
            page(in: file, at: offset).flatMap {
                page -> Result<(value: Audio?, next: Int)?, ByteReaderError> in
                guard page.isStart else {
                    return .success(nil)
                }
                return codec(in: file, at: offset).map { codec in
                    (codec.map { Audio(codec: $0, offset: offset) }, page.end)
                }
            }
        }
        .map { $0.compact().first }
    }

    /// Finds the encoding of the stream that starts at `offset`, or returns `nil` if it is not
    /// audio that this library can read.
    ///
    /// The type of an Ogg file is that of its first stream. So the type of the rest of the file is
    /// that of the stream that starts there.
    private static func codec(
        in file: ByteSection, at offset: Int
    ) -> Result<Codec?, ByteReaderError> {
        file.decode(at: offset, upTo: startLength) { bytes in
            switch FileType.detect(in: Data([UInt8](copying: bytes)))?.type {
                case .ogg: .vorbis
                case .opus: .opus
                case .oga: .flac
                default: nil
            }
        }
    }

    // MARK: - Packets

    /// One page of a file.
    private struct Page {
        /// A Boolean value that indicates whether a stream starts with this page.
        let isStart: Bool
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
            .flatMap { isStart, stream, lengths in
                parts(in: file, from: offset + headerLength + lengths.count, lengths)
                    .map { parts in
                        let size = parts.reduce(0) { $0 + $1.content.size }
                        return Page(
                            isStart: isStart, stream: stream, parts: parts,
                            end: offset + headerLength + lengths.count + size)
                    }
            }
    }

    /// Decodes the header of a page.
    ///
    /// - Returns: Whether a stream starts here, the number of the stream, and the length of each
    ///   segment. The result is `nil` if the bytes are not a valid header.
    private static func fields(
        of header: RawSpan
    ) -> (isStart: Bool, stream: UInt32, lengths: [UInt8])? {
        guard header.starts(with: marker), let flags = header.byte(at: 5),
            let stream = header.integer(UInt32.self, at: 14, order: .littleEndian),
            let count = header.byte(at: headerLength - 1).map(Int.init)
        else {
            return nil
        }
        let lengths = header.extracting(droppingFirst: headerLength).extracting(first: count)
        return lengths.byteCount == count
            ? (flags & 0x02 != 0, stream, [UInt8](copying: lengths)) : nil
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
