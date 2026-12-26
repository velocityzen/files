import FP
import Foundation

/// MP4 and QuickTime files, whether they hold sound or pictures too, keep everything that
/// describes them in one box
package enum Movie {
    /// The box, or nil in a file without one. It can come after gigabytes of pictures, which
    /// are stepped over.
    package static func box(in file: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        file.chunk("moov", .iso)
    }

    /// The values with the wanted names in the lists of items. A list is in one of two boxes,
    /// and names its items in one of two ways: with four characters, as iTunes does, or with
    /// long names, such as `com.apple.quicktime.make`. Those are in a box of their own, and an
    /// item has the number of its name.
    package static func items(
        in movie: ByteSection, named wanted: Set<String>
    ) -> Result<[MovieValue], MediaTagsError> {
        userData(in: movie)
            .flatMapFound { $0.chunk("meta", .iso) }
            .bind { _ in movie.chunk("meta", .iso) }
            .map { first, second in [first, second].compact() }
            .flatMap { lists in lists.traverse { items(inMetadata: $0, named: wanted) } }
            .map { $0.flatMap(\.self) }
    }

    private static func items(
        inMetadata metadata: ByteSection, named wanted: Set<String>
    ) -> Result<[MovieValue], MediaTagsError> {
        boxes(in: metadata)
            .bind { boxes in boxes.chunk("keys", .iso).mapFound(keys) }
            .bind { boxes, _ in
                boxes.chunk("ilst", .iso).mapFound { list in list.chunks(.iso) }
            }
            .flatMap { _, keys, items in
                (items ?? []).traverse { item in
                    let name = keys?[item.name] ?? item.name
                    return wanted.contains(name)
                        ? MovieValue.read(item, named: name) : .success(nil)
                }
            }
            .map { $0.compact() }
    }

    /// The texts with the wanted names in the oldest list, which many cameras write
    package static func userTexts(
        in movie: ByteSection, named wanted: Set<String>
    ) -> Result<[MovieValue], MediaTagsError> {
        userData(in: movie)
            .mapFound { list in list.chunks(.iso) }
            .map { texts in (texts ?? []).filter { wanted.contains($0.name) } }
            .flatMap { texts in texts.traverse(MovieValue.readText) }
            .map { $0.compact() }
    }

    /// When the file says it was made. It is in UTC by the standard, but some cameras write
    /// their own time.
    package static func created(_ movie: ByteSection) -> Result<CaptureDate?, MediaTagsError> {
        movie.chunk("mvhd", .iso)
            .mapFound { header in header.read(at: 0, upTo: 12) }
            .map { header in header.flatMap(created) }
    }

    /// The seconds after a version, as wide as the version says
    private static func created(_ header: Data) -> CaptureDate? {
        let written =
            header.first == 0
            ? header.integer(UInt32.self, at: 4, .big).map(Int.init)
            : header.integer(UInt64.self, at: 4, .big).flatMap(Int.init(exactly:))
        return written.flatMap { seconds in
            // Counted from 1904. A date before 1970 is from a program that counted from 1970.
            let from1904To1970 = (66 * 365 + 17) * 86_400
            return CaptureDate(
                secondsSince1970: seconds >= from1904To1970 ? seconds - from1904To1970 : seconds)
        }
    }

    /// The box that holds the oldest list, and most often one of the others. Some dashcams keep data of
    /// their own in it, which are no boxes, and then it counts as missing.
    private static func userData(in movie: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        movie.chunk("udta", .iso).flatMapFound { box in
            box.read(at: 0, upTo: 4).map { start in
                let length = start.integer(UInt32.self, at: 0, .big).map(Int.init) ?? 0
                return length == 1 || length >= 8 && length <= box.size ? box : nil
            }
        }
    }

    /// The boxes in a `meta` box. MP4 puts a version of four bytes before them, and QuickTime
    /// does not.
    private static func boxes(in metadata: ByteSection) -> Result<ByteSection, MediaTagsError> {
        metadata.read(at: 0, upTo: 8).flatMap { start in
            metadata.section(from: start.name(at: 4) == "hdlr" ? 0 : 4)
        }
    }

    /// The names in a box of keys, by the four bytes that an item with the name has instead of
    /// one. Each is written as a box is: a length, a kind of name, and the name. A version and
    /// a count come first.
    private static func keys(in box: ByteSection) -> Result<[String: String], MediaTagsError> {
        box.readAll()
            .flatMap { bytes in ByteSection(ByteReader(bytes)).chunks(.iso, from: 8) }
            .flatMap { keys in keys.traverse { $0.content.readAll() } }
            .map { names in
                names.enumerated().reduce(into: [:]) { keys, name in
                    keys[number(name.offset + 1)] = name.element.text(.utf8)
                }
            }
    }

    /// A number as the name of an item has it
    private static func number(_ value: Int) -> String {
        String(
            String.UnicodeScalarView(
                [24, 16, 8, 0].map { Unicode.Scalar(UInt8(truncatingIfNeeded: value >> $0)) }))
    }
}
