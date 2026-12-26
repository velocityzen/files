import FP
import Foundation
import MediaBytes

/// MKV and WebM files. One element, the segment, holds everything: general information, tags,
/// and clusters with the video, which are never read.
enum Matroska {
    static let marker = Data([0x1A, 0x45, 0xDF, 0xA3])

    /// What an element is, as the format numbers it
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

    /// Empty tags if nothing describes the file
    static func tags(in file: ByteSection) -> Result<VideoTags, MediaTagsError> {
        file.elements { $0.identifier == Identifier.segment }
            .map { elements in
                elements.last { $0.identifier == Identifier.segment }?.content
            }
            .mapFound { segment in
                descriptions(in: segment)
                    .bind { elements in information(in: elements) }
                    .bind { elements, _ in MatroskaTags.read(elements) }
                    .map { _, information, tags in videoTags(information, tags) }
            }
            .map { $0 ?? VideoTags() }
    }

    private static func videoTags(
        _ information: Information, _ tags: MatroskaTags
    ) -> VideoTags {
        VideoTags(
            title: information.title ?? tags.title, show: tags.show, season: tags.season,
            episode: tags.episode, captured: information.date)
    }

    // MARK: - Finding elements

    /// The elements before the first cluster. If the information or the tags are not among
    /// them, they are looked up in the list that says where everything is.
    private static func descriptions(in segment: ByteSection) -> Result<
        [EBMLElement], MediaTagsError
    > {
        segment.elements { $0.identifier == Identifier.cluster }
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

    /// Where an element is, from the start of the segment
    private struct Place {
        let identifier: UInt32
        let position: Int
    }

    /// The places in every list among the elements, and in the lists that those name. The
    /// first list can have no room for all, so a program writes a second at the end. If a
    /// file was cut and has lost that one, the places in the first still count.
    private static func places(
        in elements: [EBMLElement], of segment: ByteSection
    ) -> Result<[Place], MediaTagsError> {
        elements.filter { $0.identifier == Identifier.seekHead }
            .traverse(places)
            .map { $0.flatMap(\.self) }
            .bind { places in
                places.filter {
                    $0.identifier == Identifier.seekHead && $0.position < segment.size
                }
                .traverse { element(at: $0, in: segment) }
                .flatMap { lists in lists.compact().traverse(Self.places) }
            }
            .map { places, more in places + more.flatMap(\.self) }
    }

    private static func places(in list: EBMLElement) -> Result<[Place], MediaTagsError> {
        list.children()
            .map { children in children.filter { $0.identifier == Identifier.seek } }
            .flatMap { entries in entries.traverse(place) }
            .map { $0.compact() }
    }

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

    /// Nil if something else is there, because a program moved the element and left the list
    private static func element(
        at place: Place, in segment: ByteSection
    ) -> Result<EBMLElement?, MediaTagsError> {
        segment.element(at: place.position).map(\.value).map {
            $0.identifier == place.identifier ? $0 : nil
        }
    }

    // MARK: - Information

    private struct Information {
        var title: String?
        var date: CaptureDate?
    }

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

    /// The nanoseconds since 2001, which are fewer than none before it
    private static func date(_ bytes: Data) -> CaptureDate? {
        bytes.integer(UInt64.self, at: 0, .big).map(Int64.init(bitPattern:)).flatMap { time in
            let (seconds, rest) = time.quotientAndRemainder(dividingBy: 1_000_000_000)
            let from1970To2001 = 978_307_200
            return CaptureDate(
                secondsSince1970: Int(seconds) + (rest < 0 ? -1 : 0) + from1970To2001)
        }
    }
}
