import BytesReader
import FP
import Foundation

/// Reads the tags of MKV and WebM files.
///
/// One element, the segment, contains all other elements: general information, tags, and clusters
/// with the audio and video. This parser never reads the clusters.
enum Matroska {
    /// The first four bytes of each MKV or WebM file.
    static let marker = Data([0x1A, 0x45, 0xDF, 0xA3])

    /// The numbers that the format gives to its elements.
    enum Identifier {
        static let segment: UInt32 = 0x1853_8067
        static let cluster: UInt32 = 0x1F43_B675

        static let seekHead: UInt32 = 0x114D_9B74
        static let seek: UInt32 = 0x4DBB
        static let seekIdentifier: UInt32 = 0x53AB
        static let seekPosition: UInt32 = 0x53AC

        static let information: UInt32 = 0x1549_A966
        static let title: UInt32 = 0x7BA9
        static let date: UInt32 = 0x4461

        static let tags: UInt32 = 0x1254_C367
    }

    /// Reads the tags of a file. Each tag is `nil` if nothing describes the file.
    static func tags(in file: ByteSection) -> Result<VideoTags, MediaTagsError> {
        file.elements { $0.identifier == Identifier.segment }
            .map { elements in
                elements.last { $0.identifier == Identifier.segment }
            }
            .mapFound { segment in
                descriptions(in: segment)
                    .bind { elements in information(in: elements) }
                    .bind { elements, _ in MatroskaTags.read(elements) }
                    .map { _, information, tags in videoTags(information, tags) }
            }
            .map { $0 ?? VideoTags() }
    }

    /// Combines the general information and the tags. The title in the information comes first.
    private static func videoTags(
        _ information: Information, _ tags: MatroskaTags
    ) -> VideoTags {
        VideoTags(
            title: information.title ?? tags.title, show: tags.show, season: tags.season,
            episode: tags.episode, captureDate: information.date)
    }

    // MARK: - Finding elements

    /// Finds the elements that describe the file.
    ///
    /// These are usually before the first cluster. If the information or the tags are not there,
    /// this looks for them in the seek list, which says where each element of the segment is.
    ///
    /// If the file ends early, this finds the elements that are complete.
    private static func descriptions(in segment: EBMLElement) -> Result<
        [EBMLElement], MediaTagsError
    > {
        segment.content
            .elements(canEndEarly: segment.isOpen) { $0.identifier == Identifier.cluster }
            .flatMap { first in
                let wanted = [Identifier.information, Identifier.tags].filter { identifier in
                    !first.contains { $0.identifier == identifier }
                }
                return wanted.isEmpty
                    ? .success(first)
                    : places(in: first, of: segment)
                        .map { places in places.filter { wanted.contains($0.identifier) } }
                        .flatMap { places in places.traverse { element(at: $0, in: segment) } }
                        .map { found in first + found.compact() }
            }
    }

    /// An entry in a seek list, which says where one element is.
    fileprivate struct Place: Hashable {
        let identifier: UInt32
        /// The offset of the element, from the start of the segment.
        let position: Int
    }

    /// Reads the places in all seek lists of a segment.
    ///
    /// If the first list has no room for all elements, programs write a second one at the end of
    /// the file. The first list has an entry for the second. If the file was cut and the second
    /// list is missing, the places in the first list are still used.
    ///
    /// A list can name the same place many times. The result has each place once.
    ///
    /// - Parameters:
    ///   - elements: The elements before the first cluster.
    ///   - segment: The segment.
    private static func places(
        in elements: [EBMLElement], of segment: EBMLElement
    ) -> Result<[Place], MediaTagsError> {
        elements.filter { $0.identifier == Identifier.seekHead }
            .traverse(places)
            .map { $0.flatMap(\.self).unique }
            .bind { places in
                places.filter { $0.identifier == Identifier.seekHead }
                    .traverse { element(at: $0, in: segment) }
                    .flatMap { lists in lists.compact().traverse(Self.places) }
            }
            .map { places, more in (places + more.flatMap(\.self)).unique }
    }

    /// Reads the places in one seek list.
    private static func places(in list: EBMLElement) -> Result<[Place], MediaTagsError> {
        list.children()
            .map { children in children.filter { $0.identifier == Identifier.seek } }
            .flatMap { entries in entries.traverse(place) }
            .map { $0.compact() }
    }

    /// Reads one entry of a seek list, or `nil` if a part of the entry is missing.
    private static func place(_ entry: EBMLElement) -> Result<Place?, MediaTagsError> {
        entry.children()
            .bind { parts in parts.number(Identifier.seekIdentifier) }
            .bind { parts, _ in parts.number(Identifier.seekPosition) }
            .map { _, identifier, position in
                guard let identifier, let position else {
                    return nil
                }
                return Place(
                    identifier: UInt32(truncatingIfNeeded: identifier), position: position)
            }
    }

    /// Reads the element at a place.
    ///
    /// The result is `nil` if the element is not there. This occurs if a program moved the element
    /// and did not update the seek list, or if the file ends early.
    private static func element(
        at place: Place, in segment: EBMLElement
    ) -> Result<EBMLElement?, MediaTagsError> {
        segment.content.identifier(at: place.position).flatMap { identifier in
            identifier == place.identifier
                ? segment.content.element(at: place.position, canEndEarly: segment.isOpen)
                    .map { $0?.value }
                : .success(nil)
        }
    }

    // MARK: - Information

    /// The general information about the file.
    private struct Information {
        var title: String?
        var date: CaptureDate?
    }

    /// Reads the general information of a segment.
    private static func information(in elements: [EBMLElement]) -> Result<
        Information, MediaTagsError
    > {
        elements.children(of: Identifier.information)
            .bind { values in values.bytes(Identifier.title) }
            .bind { values, _ in values.bytes(Identifier.date) }
            .map { _, title, date in
                Information(title: title?.text(.utf8), date: date.flatMap(self.date))
            }
    }

    /// Decodes a date. The format stores the number of nanoseconds since the start of 2001, which
    /// is negative for an earlier date.
    private static func date(_ bytes: Data) -> CaptureDate? {
        bytes.integer(UInt64.self, at: 0, .big).map(Int64.init(bitPattern:)).flatMap { time in
            let (seconds, rest) = time.quotientAndRemainder(dividingBy: 1_000_000_000)
            let from1970To2001 = 978_307_200
            return CaptureDate(
                secondsSince1970: Int(seconds) + (rest < 0 ? -1 : 0) + from1970To2001)
        }
    }
}

extension [Matroska.Place] {
    /// The places in the same order, without those that are there twice.
    fileprivate var unique: [Matroska.Place] {
        var seen: Set<Matroska.Place> = []
        return filter { seen.insert($0).inserted }
    }
}
