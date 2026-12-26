import FP
import Foundation
import MediaBytes

/// The tag at the end of Monkey's Audio and WavPack files: a list of names and values, and
/// then a footer that says how long it is
enum APE {
    static let names = TagNames(
        title: ["TITLE"], artist: ["ARTIST"], album: ["ALBUM"],
        albumArtist: ["ALBUM ARTIST", "ALBUMARTIST", "ALBUM_ARTIST"],
        track: ["TRACK", "TRACKNUMBER"], trackTotal: ["TRACKTOTAL", "TOTALTRACKS"],
        disc: ["DISC", "DISCNUMBER"], discTotal: ["DISCTOTAL", "TOTALDISCS"],
        date: ["DATE", "YEAR"],
        genre: ["GENRE"], composer: ["COMPOSER"])
    private static let wanted = names.all

    private static let marker = Data("APETAGEX".utf8)
    private static let footerLength = 32
    /// Names have up to 255 bytes, and a zero after them
    private static let longestStart = 8 + 256

    /// Empty tags if the file has no such tag
    static func tags(in file: ByteSection) -> Result<MusicTags, MediaTagsError> {
        // An ID3v1 tag can come after it
        [0, ID3v1.size].firstValue { after in items(in: file, endingAt: file.size - after) }
            .map { MusicTags($0 ?? [], names) }
    }

    /// The wanted texts of the tag that ends at `end`, or nil if none does
    private static func items(in file: ByteSection, endingAt end: Int) -> Result<
        [TagText]?, MediaTagsError
    > {
        guard end >= footerLength else {
            return .success(nil)
        }
        return file.read(at: end - footerLength, count: footerLength)
            .map { footer in footer.starts(with: marker) ? footer : nil }
            .mapFound { footer in
                Result.fromOptional(sizeAndCount(in: footer), error: .damaged)
                    .bind { size, _ in
                        file.section(at: end - size, count: size - footerLength)
                    }
                    .flatMap { sizes, list in texts(in: list, count: sizes.count) }
            }
    }

    /// The size counts the items and the footer, and not the header that can be before them
    private static func sizeAndCount(in footer: Data) -> (size: Int, count: Int)? {
        footer.integer(UInt32.self, at: 12, .little).flatMap { size in
            footer.integer(UInt32.self, at: 16, .little).map { (Int(size), Int($0)) }
        }
    }

    private static func texts(in list: ByteSection, count: Int) -> Result<
        [TagText], MediaTagsError
    > {
        unfold(from: (offset: 0, left: count)) { offset, left in
            left == 0
                ? .success(nil)
                : item(in: list, at: offset).map { text, next in (text, (next, left - 1)) }
        }
        .map { $0.compact() }
    }

    /// The item at `offset`, if it is one of the wanted, and where the next one starts
    private static func item(in list: ByteSection, at offset: Int) -> Result<
        (TagText?, next: Int), MediaTagsError
    > {
        list.read(at: offset, upTo: longestStart)
            .flatMap { .fromOptional(ItemStart($0), error: .damaged) }
            .bind { start in list.section(at: offset + start.length, count: start.valueLength) }
            .bind { start, value in text(of: value, start) }
            .map { start, value, text in (text, offset + start.length + value.size) }
    }

    private static func text(of value: ByteSection, _ start: ItemStart) -> Result<
        TagText?, MediaTagsError
    > {
        guard start.isText, wanted.contains(start.name) else {
            return .success(nil)
        }
        // A zero comes between several texts, and the first of them counts
        return value.readAll().map { TagText(name: start.name, text: $0.text(.utf8)) }
    }

    /// What comes before the value of an item
    private struct ItemStart {
        let valueLength: Int
        /// Not a picture or a link
        let isText: Bool
        /// In capitals, because programs write small and capital letters as they like
        let name: String
        /// In bytes
        let length: Int

        init?(_ bytes: Data) {
            guard let valueLength = bytes.integer(UInt32.self, at: 0, .little),
                let flags = bytes.integer(UInt32.self, at: 4, .little),
                let end = bytes.dropFirst(8).firstIndex(of: 0)
            else {
                return nil
            }
            self.valueLength = Int(valueLength)
            self.isText = flags & 0b110 == 0
            self.length = end - bytes.startIndex + 1
            self.name = bytes[..<end].dropFirst(8).text(.latin1)?.uppercased() ?? ""
        }
    }
}
