import Bytes
import BytesReader
import FP

/// Reads the tags of MKV and WebM files.
///
/// One element, the segment, contains all other elements: general information, tags, and clusters
/// with the audio and video. This parser never reads the clusters.
enum Matroska {
    /// The first four bytes of each MKV or WebM file.
    static let marker: [UInt8] = [0x1A, 0x45, 0xDF, 0xA3]

    /// The numbers that the format gives to its elements.
    enum Identifier {
        static let segment = ChunkName(code: 0x1853_8067)
        static let cluster = ChunkName(code: 0x1F43_B675)

        static let seekHead = ChunkName(code: 0x114D_9B74)
        static let seek = ChunkName(code: 0x4DBB)
        static let seekIdentifier = ChunkName(code: 0x53AB)
        static let seekPosition = ChunkName(code: 0x53AC)

        static let information = ChunkName(code: 0x1549_A966)
        static let title = ChunkName(code: 0x7BA9)
        static let date = ChunkName(code: 0x4461)

        static let tags = ChunkName(code: 0x1254_C367)
    }

    /// Reads the tags of a file. Each tag is `nil` if nothing describes the file.
    static func tags(in file: ByteSection) -> Result<VideoTags, ByteReaderError> {
        file.chunks(layout: .ebml, canEndEarly: true) { $0.name == Identifier.segment }
            .flatMap { elements in
                // Without a segment, the most important part of the file is missing
                .fromOptional(elements.last { $0.name == Identifier.segment }, error: .damaged)
            }
            .flatMap(descriptions)
            .bind { elements in information(in: elements) }
            .bind { elements, _ in MatroskaTags.read(elements) }
            .map { _, information, tags in videoTags(information, tags) }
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
    private static func descriptions(in segment: Chunk) -> Result<
        [Chunk], ByteReaderError
    > {
        segment.content
            .chunks(layout: .ebml, canEndEarly: true) { $0.name == Identifier.cluster }
            .flatMap { elements in complete(elements, in: segment) }
            .flatMap { first in
                let wanted = [Identifier.information, Identifier.tags].filter { identifier in
                    !first.contains { $0.name == identifier }
                }
                return wanted.isEmpty
                    ? .success(first)
                    : places(in: first, of: segment)
                        .map { places in places.filter { wanted.contains($0.identifier) } }
                        .flatMap { places in places.traverse { element(at: $0, in: segment) } }
                        .map { found in first + found.compact() }
            }
    }

    /// Returns the elements of a segment that are complete.
    ///
    /// An element is too long if the file ends early. In a segment that is complete, this is damage,
    /// and only a cluster can be too long there.
    private static func complete(
        _ elements: [Chunk], in segment: Chunk
    ) -> Result<[Chunk], ByteReaderError> {
        let isDamaged =
            !segment.isOpen && elements.contains { $0.isOpen && $0.name != Identifier.cluster }
        return isDamaged ? .failure(.damaged) : .success(elements.filter { !$0.isOpen })
    }

    /// An entry in a seek list, which says where one element is.
    fileprivate struct Place: Hashable {
        let identifier: ChunkName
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
        in elements: [Chunk], of segment: Chunk
    ) -> Result<[Place], ByteReaderError> {
        elements.filter { $0.name == Identifier.seekHead }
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
    private static func places(in list: Chunk) -> Result<[Place], ByteReaderError> {
        list.children()
            .map { children in children.filter { $0.name == Identifier.seek } }
            .flatMap { entries in entries.traverse(place) }
            .map { $0.compact() }
    }

    /// Reads one entry of a seek list, or `nil` if a part of the entry is missing.
    private static func place(_ entry: Chunk) -> Result<Place?, ByteReaderError> {
        entry.children()
            .bind { parts in parts.number(Identifier.seekIdentifier) }
            .bind { parts, _ in parts.number(Identifier.seekPosition) }
            .map { _, identifier, position in
                guard let identifier, let position else {
                    return nil
                }
                return Place(
                    identifier: ChunkName(code: UInt32(truncatingIfNeeded: identifier)),
                    position: position)
            }
    }

    /// Reads the element at a place.
    ///
    /// The result is `nil` if the element is not there. This occurs if a program moved the element
    /// and did not update the seek list, or if the file ends early. The bytes at the place can then
    /// be anything, so damage there is not damage to the file.
    private static func element(
        at place: Place, in segment: Chunk
    ) -> Result<Chunk?, ByteReaderError> {
        segment.content
            .chunks(layout: .ebml, from: place.position, canEndEarly: true) { _ in true }
            .map { elements in elements.filter { $0.name == place.identifier } }
            .flatMapError { error in error == .damaged ? .success([]) : .failure(error) }
            .flatMap { elements in complete(elements, in: segment) }
            .map(\.first)
    }

    // MARK: - Information

    /// The general information about the file.
    private struct Information {
        var title: String?
        var date: CaptureDate?
    }

    /// Reads the general information of a segment.
    private static func information(in elements: [Chunk]) -> Result<
        Information, ByteReaderError
    > {
        elements.children(of: Identifier.information)
            .bind { values in values.text(Identifier.title) }
            .bind { values, _ in values.value(Identifier.date, date) }
            .map { _, title, date in Information(title: title, date: date) }
    }

    /// Decodes a date. The format stores the number of nanoseconds since the start of 2001, which
    /// is negative for an earlier date.
    private static func date(_ bytes: RawSpan) -> CaptureDate? {
        bytes.integer(Int64.self, at: 0, order: .bigEndian).flatMap { time in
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
