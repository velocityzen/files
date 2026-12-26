import FP
import Foundation
import MediaBytes

/// Ogg stores packets cut up into pages. The first packet says what the sound is encoded with,
/// and the second holds the tags.
enum Ogg {
    static let marker = Data("OggS".utf8)
    /// A page's header up to the lengths of its segments, and the most lengths there are
    private static let headerLength = 27
    private static let maximumSegments = 255

    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        firstPages(in: file)
            .map(packets)
            .flatMap { packets in
                .fromOptional(packets.count >= 2 ? (packets[0], packets[1]) : nil, error: .damaged)
            }
            .bind { sound, _ in sound.read(at: 0, upTo: 8) }
            .flatMap { _, comments, codec in tags(in: comments, codec: codec) }
    }

    private static func tags(in comments: ByteSection, codec: Data) -> Result<
        MusicTags, MediaTagsError
    > {
        if codec.starts(with: [1] + Data("vorbis".utf8)) {
            // A 3 and the same name again come first
            comments.section(from: 7).flatMap(VorbisComments.tags(in:))
        } else if codec.starts(with: Data("OpusHead".utf8)) {
            // "OpusTags" comes first
            comments.section(from: 8).flatMap(VorbisComments.tags(in:))
        } else if codec.starts(with: [0x7F] + Data("FLAC".utf8)) {
            FLAC.tags(inBlock: comments)
        } else {
            .failure(.wrongKind)
        }
    }

    // MARK: - Packets

    private struct Page {
        /// The stream that the page belongs to. A file can hold several at once.
        let stream: UInt32
        let parts: [Part]
        let end: Int
    }

    /// The part of a packet that is in one page
    private struct Part {
        let content: ByteSection
        /// Whether the packet ends with it, and does not go on in the stream's next page
        let isEnd: Bool
    }

    private static func packets(of pages: [Page]) -> [ByteSection] {
        pages.flatMap(\.parts)
            .split(after: \.isEnd)
            .map { parts in ByteSection(joining: parts.map(\.content)) }
    }

    /// The pages of the stream that starts the file, up to the end of its second packet
    private static func firstPages(in file: ByteSection) -> Result<[Page], MediaTagsError> {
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

    private static func page(in file: ByteSection, at offset: Int) -> Result<
        Page, MediaTagsError
    > {
        file.read(at: offset, upTo: headerLength + maximumSegments)
            .flatMap { header in .fromOptional(fields(of: header), error: .damaged) }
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

    /// The stream, and the lengths of the segments
    private static func fields(of header: Data) -> (stream: UInt32, lengths: Data)? {
        guard header.starts(with: marker),
            let stream = header.integer(UInt32.self, at: 14, .little),
            let count = header.integer(UInt8.self, at: 26, .big),
            let lengths = header.bytes(at: headerLength, count: Int(count))
        else {
            return nil
        }
        return (stream, lengths)
    }

    /// A segment of 255 bytes goes on in the next one, and any other ends its packet
    private static func parts(in file: ByteSection, from start: Int, _ lengths: Data) -> Result<
        [Part], MediaTagsError
    > {
        let sizes = Array(lengths).split(after: { $0 < 255 }).map { segments in
            (length: segments.reduce(0) { $0 + Int($1) }, isEnd: segments.last != 255)
        }
        let starts = sizes.reduce(into: [start]) { $0.append($0[$0.count - 1] + $1.length) }
        return Array(zip(starts, sizes)).traverse { start, size in
            file.section(at: start, count: size.length)
                .map { Part(content: $0, isEnd: size.isEnd) }
        }
    }
}
