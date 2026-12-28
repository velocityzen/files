import Bytes
import BytesReader
import FP

/// Reads the APE tag at the end of Monkey's Audio, WavPack and some MP3 files.
///
/// The tag is a list of names and values. A footer after the list says how long it is.
enum APE {
    /// The names of the values in an APE tag.
    static let names = TagNames(
        title: ["TITLE"], artist: ["ARTIST"], album: ["ALBUM"],
        albumArtist: ["ALBUM ARTIST", "ALBUMARTIST", "ALBUM_ARTIST"],
        track: ["TRACK", "TRACKNUMBER"], trackTotal: ["TRACKTOTAL", "TOTALTRACKS"],
        disc: ["DISC", "DISCNUMBER"], discTotal: ["DISCTOTAL", "TOTALDISCS"],
        date: ["DATE", "YEAR"],
        genre: ["GENRE"], composer: ["COMPOSER"])
    private static let wanted = names.all

    /// The first bytes of the footer.
    private static let marker = Array("APETAGEX".utf8)
    /// The length of the footer, in bytes.
    private static let footerLength = 32
    /// The maximum length of the part before a value: two numbers of four bytes, a name of up to
    /// 255 bytes, and a zero.
    private static let longestStart = 8 + 256

    /// Reads the tags of a file. Each tag is `nil` if the file has no APE tag.
    static func tags(in file: ByteSection) -> Result<MusicTags, ByteReaderError> {
        // An ID3v1 tag can follow the APE tag
        [0, ID3v1.size].firstValue { after in items(in: file, endingAt: file.size - after) }
            .map { MusicTags($0 ?? [], names) }
    }

    /// Reads the wanted texts of the tag that ends at an offset, or `nil` if no tag ends there.
    private static func items(in file: ByteSection, endingAt end: Int) -> Result<
        [TagText]?, ByteReaderError
    > {
        guard end >= footerLength else {
            return .success(nil)
        }
        return file.decode(at: end - footerLength, upTo: footerLength, sizeAndCount)
            .mapFound { size, count in
                file.section(at: end - size, count: size - footerLength)
                    .flatMap { list in texts(in: list, count: count) }
            }
    }

    /// Returns the size of the tag and the number of its items, or `nil` if the bytes are not the
    /// footer of a tag.
    ///
    /// The size includes the items and the footer. It does not include the optional header.
    private static func sizeAndCount(in footer: RawSpan) -> (size: Int, count: Int)? {
        guard footer.starts(with: marker),
            let size = footer.integer(UInt32.self, at: 12, order: .littleEndian),
            let count = footer.integer(UInt32.self, at: 16, order: .littleEndian)
        else {
            return nil
        }
        return (Int(size), Int(count))
    }

    /// Reads the wanted texts in a list of items.
    private static func texts(in list: ByteSection, count: Int) -> Result<
        [TagText], ByteReaderError
    > {
        unfold(from: (offset: 0, left: count)) { offset, left in
            left == 0
                ? .success(nil)
                : item(in: list, at: offset).map { text, next in (text, (next, left - 1)) }
        }
        .map { $0.compact() }
    }

    /// Reads the item at `offset`.
    ///
    /// - Returns: The text, or `nil` if the item is not wanted, with the offset of the next item.
    private static func item(in list: ByteSection, at offset: Int) -> Result<
        (TagText?, next: Int), ByteReaderError
    > {
        list.decode(at: offset, upTo: longestStart) { ItemStart($0) }
            .flatMap { .fromOptional($0, error: .damaged) }
            .bind { start in list.section(at: offset + start.length, count: start.valueLength) }
            .bind { start, value in text(of: value, start) }
            .map { start, value, text in (text, offset + start.length + value.size) }
    }

    /// Reads the text of an item, or `nil` if the item is not wanted.
    private static func text(of value: ByteSection, _ start: ItemStart) -> Result<
        TagText?, ByteReaderError
    > {
        guard start.isText, wanted.contains(start.name) else {
            return .success(nil)
        }
        // Zeros separate several texts in one item, and only the first text counts
        return value.decode { TagText(name: start.name, text: $0.text(encoding: .utf8)) }
    }

    /// The part of an item before its value.
    private struct ItemStart {
        /// The length of the value, in bytes.
        let valueLength: Int
        /// A Boolean value that indicates whether the value is text, and not a picture or a link.
        let isText: Bool
        /// The name in uppercase, because programs do not agree on the letter case.
        let name: String
        /// The length of this part, in bytes.
        let length: Int

        /// Decodes the start of an item. The result is `nil` if the bytes end too early.
        init?(_ bytes: RawSpan) {
            guard let valueLength = bytes.integer(UInt32.self, at: 0, order: .littleEndian),
                let flags = bytes.integer(UInt32.self, at: 4, order: .littleEndian),
                let end = bytes.offset(of: 0, from: 8)
            else {
                return nil
            }
            self.valueLength = Int(valueLength)
            self.isText = flags & 0b110 == 0
            self.length = end + 1
            self.name =
                bytes.text(at: 8, count: end - 8, encoding: .isoLatin1)?.uppercased() ?? ""
        }
    }
}
