import FP
import Foundation
import MediaBytes

/// What the tags of a Matroska file say. Each tag has a name, and a level that says what it is
/// about, because an episode, its season and its show all have a title and a number.
struct MatroskaTags {
    private enum Identifier {
        static let tag: UInt32 = 0x7373
        static let targets: UInt32 = 0x63C0
        static let level: UInt32 = 0x68CA
        /// The track, edition, chapter or attachment that a tag is about
        static let others: [UInt32] = [0x63C5, 0x63C9, 0x63C4, 0x63C6]
        static let value: UInt32 = 0x67C8
        static let name: UInt32 = 0x45A3
        static let text: UInt32 = 0x4487
    }

    private enum Level {
        static let show = 70
        static let season = 60
        /// Also of a film, and of tags that do not say it
        static let episode = 50
    }

    private struct Tag {
        let level: Int
        /// In capitals
        let name: String
        let text: String
    }

    private let tags: [Tag]

    /// The tags in all the elements of a segment that hold some
    static func read(_ elements: [EBMLElement]) -> Result<MatroskaTags, MediaTagsError> {
        elements.children(of: Matroska.Identifier.tags)
            .map { children in children.filter { $0.identifier == Identifier.tag } }
            .flatMap { tags in tags.traverse(values) }
            .map { MatroskaTags(tags: $0.flatMap(\.self)) }
    }

    var title: String? { text("TITLE", at: Level.episode) }

    // ffmpeg writes names of its own, all at one level

    var show: String? { text("TITLE", at: Level.show) ?? text("SHOW", at: Level.episode) }

    var season: Int? {
        number("PART_NUMBER", at: Level.season) ?? number("SEASON_NUMBER", at: Level.episode)
    }

    var episode: Int? {
        number("PART_NUMBER", at: Level.episode) ?? number("EPISODE_SORT", at: Level.episode)
    }

    private func text(_ name: String, at level: Int) -> String? {
        tags.first { $0.level == level && $0.name == name }?.text
    }

    private func number(_ name: String, at level: Int) -> Int? {
        text(name, at: level).flatMap { text in
            Int(text.prefix { ("0"..."9").contains($0) })
        }
    }

    /// The values of one tag that is about the whole file, a season or a show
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

    /// The level of a tag, or nil if the tag is about a part of the file, such as one track
    private static func level(_ children: [EBMLElement]) -> Result<Int?, MediaTagsError> {
        children.children(of: Identifier.targets)
            .bind { targets in Identifier.others.traverse { targets.number($0) } }
            .bind { targets, _ in targets.number(Identifier.level) }
            .map { _, others, level in
                // Zero is for all tracks, and so for the file
                others.compact().allSatisfy { $0 == 0 } ? level ?? Level.episode : nil
            }
    }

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
