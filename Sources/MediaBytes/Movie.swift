import FP
import Foundation

/// Reads the values that describe an MP4 or QuickTime file.
///
/// These files keep all descriptions in one box with the name `moov`, for audio and for video.
package enum Movie {
    /// Finds the `moov` box of a file.
    ///
    /// The box can come after gigabytes of audio and video. Those are skipped, not read.
    ///
    /// - Returns: The content of the box, or `nil` if the file has none.
    package static func box(in file: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        file.chunk("moov", .iso)
    }

    /// Reads the values that have one of the wanted names.
    ///
    /// A list of values can be in two places: in the `meta` box of the movie, or in the `meta` box
    /// of its user data. It can also name its values in two ways. iTunes uses names of four
    /// characters, such as `©nam`. Phones use long names, such as `com.apple.quicktime.make`. A
    /// separate `keys` box holds the long names, and each value refers to its name by number.
    ///
    /// - Parameters:
    ///   - movie: The content of the `moov` box.
    ///   - wanted: The short and long names of the values to read.
    /// - Returns: The values in file order. The user data comes first.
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

    /// Reads the values with the wanted names from one `meta` box.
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

    /// Reads the texts that have one of the wanted names from the user data.
    ///
    /// This is the oldest way to describe a QuickTime file. Many cameras still use it.
    ///
    /// - Parameters:
    ///   - movie: The content of the `moov` box.
    ///   - wanted: The names of four characters of the texts to read.
    package static func userTexts(
        in movie: ByteSection, named wanted: Set<String>
    ) -> Result<[MovieValue], MediaTagsError> {
        userData(in: movie)
            .mapFound { list in list.chunks(.iso) }
            .map { texts in (texts ?? []).filter { wanted.contains($0.name) } }
            .flatMap { texts in texts.traverse(MovieValue.readText) }
            .map { $0.compact() }
    }

    /// Reads the creation date in the header of the movie.
    ///
    /// The standard says that this date is in UTC, but some cameras write their local time.
    ///
    /// - Parameter movie: The content of the `moov` box.
    /// - Returns: The date, or `nil` if the header has none.
    package static func creationDate(
        in movie: ByteSection
    ) -> Result<CaptureDate?, MediaTagsError> {
        movie.chunk("mvhd", .iso)
            .mapFound { header in header.read(at: 0, upTo: 12) }
            .map { header in header.flatMap(creationDate(ofHeader:)) }
    }

    /// Decodes the creation date in the first bytes of an `mvhd` box.
    ///
    /// The first byte is the version of the box. In version 0 the date has 32 bits, and in later
    /// versions it has 64 bits.
    private static func creationDate(ofHeader header: Data) -> CaptureDate? {
        let written =
            header.first == 0
            ? header.integer(UInt32.self, at: 4, .big).map(Int.init)
            : header.integer(UInt64.self, at: 4, .big).flatMap(Int.init(exactly:))
        return written.flatMap { seconds in
            // The format counts seconds from 1904. A date before 1970 comes from a program that
            // counted from 1970 by mistake.
            let from1904To1970 = (66 * 365 + 17) * 86_400
            return CaptureDate(
                secondsSince1970: seconds >= from1904To1970 ? seconds - from1904To1970 : seconds)
        }
    }

    /// Finds the user data of a movie, which is the `udta` box.
    ///
    /// Some dashcams store private data in this box instead of a list of boxes. The result is `nil`
    /// for such a file, as if the box did not exist.
    private static func userData(in movie: ByteSection) -> Result<ByteSection?, MediaTagsError> {
        movie.chunk("udta", .iso).flatMapFound { box in
            box.read(at: 0, upTo: 4).map { start in
                let length = start.integer(UInt32.self, at: 0, .big).map(Int.init) ?? 0
                return length == 1 || length >= 8 && length <= box.size ? box : nil
            }
        }
    }

    /// Returns the part of a `meta` box that contains its boxes.
    ///
    /// MP4 writes a version of four bytes before the boxes, and QuickTime does not.
    private static func boxes(in metadata: ByteSection) -> Result<ByteSection, MediaTagsError> {
        metadata.read(at: 0, upTo: 8).flatMap { start in
            metadata.section(from: start.name(at: 4) == "hdlr" ? 0 : 4)
        }
    }

    /// Reads the long names in a `keys` box.
    ///
    /// The box starts with a version and a count. Each name after them has the layout of a box: a
    /// length, the type of the name, and the name itself.
    ///
    /// - Returns: The long names, by the four bytes that a value has in place of a short name.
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

    /// Returns a number in the form in which a value refers to its long name: four bytes, each
    /// as one character.
    private static func number(_ value: Int) -> String {
        String(
            String.UnicodeScalarView(
                [24, 16, 8, 0].map { Unicode.Scalar(UInt8(truncatingIfNeeded: value >> $0)) }))
    }
}
