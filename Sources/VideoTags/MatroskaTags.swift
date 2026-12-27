import BytesReader
import FP
import Foundation

/// The tags in a Matroska file.
///
/// Each tag has a name and a level. The level says whether the tag is about an episode, a season
/// or a show, because each of them can have a title and a number.
struct MatroskaTags {
    /// The numbers that the format gives to the parts of a tag.
    private enum Identifier {
        static let tag: UInt32 = 0x7373
        static let targets: UInt32 = 0x63C0
        static let level: UInt32 = 0x68CA
        /// The track, edition, chapter or attachment to which a tag applies.
        static let others: [UInt32] = [0x63C5, 0x63C9, 0x63C4, 0x63C6]
        static let value: UInt32 = 0x67C8
        static let name: UInt32 = 0x45A3
        static let text: UInt32 = 0x4487
    }

    /// The levels that the format defines.
    private enum Level {
        static let show = 70
        static let season = 60
        /// The level of an episode or a film. It is also the default if a tag has no level.
        static let episode = 50
    }

    /// One value of a tag.
    private struct Tag {
        let level: Int
        /// The name of the value, in uppercase.
        let name: String
        let text: String
    }

    private let tags: [Tag]

    /// Reads all tags of a segment.
    ///
    /// - Parameter elements: The elements that describe the file.
    static func read(_ elements: [EBMLElement]) -> Result<MatroskaTags, MediaTagsError> {
        elements.children(of: Matroska.Identifier.tags)
            .map { children in children.filter { $0.identifier == Identifier.tag } }
            .flatMap { tags in tags.traverse(values) }
            .map { MatroskaTags(tags: $0.flatMap(\.self)) }
    }

    // FFmpeg does not use levels. It writes different names, all at the level of an episode, so the
    // properties below also look for those names.

    /// The title of the episode or the film.
    var title: String? { text("TITLE", at: Level.episode) }

    /// The name of the show.
    var show: String? { text("TITLE", at: Level.show) ?? text("SHOW", at: Level.episode) }

    /// The number of the season.
    var season: Int? {
        number("PART_NUMBER", at: Level.season) ?? number("SEASON_NUMBER", at: Level.episode)
    }

    /// The number of the episode in its season.
    var episode: Int? {
        number("PART_NUMBER", at: Level.episode) ?? number("EPISODE_SORT", at: Level.episode)
    }

    /// Returns the first text that has a name at a level.
    private func text(_ name: String, at level: Int) -> String? {
        tags.first { $0.level == level && $0.name == name }?.text
    }

    /// Returns the number at the start of a text, such as 3 for `3/12`.
    private func number(_ name: String, at level: Int) -> Int? {
        text(name, at: level).flatMap { text in
            Int(text.prefix { ("0"..."9").contains($0) })
        }
    }

    /// Reads the values of one tag. The result is empty if the tag is about a part of the file.
    private static func values(of tag: EBMLElement) -> Result<[Tag], MediaTagsError> {
        tag.children()
            .bind { children in level(children) }
            .flatMap { children, level in
                guard let level else {
                    return .success([])
                }
                return children.filter { $0.identifier == Identifier.value }
                    .traverse { value(of: $0, level: level) }
                    .map { $0.compact() }
            }
    }

    /// Reads the level of a tag, or `nil` if the tag is about a part of the file, such as a track.
    private static func level(_ children: [EBMLElement]) -> Result<Int?, MediaTagsError> {
        children.children(of: Identifier.targets)
            .bind { targets in
                targets.filter { Identifier.others.contains($0.identifier) }
                    .traverse { $0.content.readAll() }
            }
            .bind { targets, _ in targets.number(Identifier.level) }
            .map { _, others, level in
                // Zero means all tracks, so the tag is about the whole file. Other identifiers
                // are random, and half of them are too large for `Int`.
                others.allSatisfy { $0.allSatisfy { $0 == 0 } } ? level ?? Level.episode : nil
            }
    }

    /// Reads one value, or `nil` if it has no name or no text.
    private static func value(of tag: EBMLElement, level: Int) -> Result<Tag?, MediaTagsError> {
        tag.children()
            .bind { parts in parts.bytes(Identifier.name) }
            .bind { parts, _ in parts.bytes(Identifier.text) }
            .map { _, name, text in
                guard let name = name?.text(.utf8), let text = text?.text(.utf8) else {
                    return nil
                }
                return Tag(level: level, name: name.uppercased(), text: text)
            }
    }
}
