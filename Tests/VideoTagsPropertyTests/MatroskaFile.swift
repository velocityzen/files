// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import HegelTesting
import MediaFuzzing

/// An element of a Matroska file
func element(_ identifier: Int, _ content: [UInt8], width: Int = 8) -> [UInt8] {
    let bytes = (0...3).reversed().map { UInt8(truncatingIfNeeded: identifier >> ($0 * 8)) }
    return Array(bytes.drop { $0 == 0 }) + big(1 << (7 * width) | content.count, width) + content
}

/// One of the many ways to put a Matroska file together
struct MatroskaFile: Sendable {
    enum Place: CaseIterable, Sendable {
        case beforeVideo, afterVideo
        /// After the video, with a list of its own that names it
        case inSecondList
    }

    var tagsPlace = Place.beforeVideo
    var isInformationAfterVideo = false
    /// As a program writes them that can't go back in the file
    var hasUnknownSizes = false
    /// Room that a program leaves for later
    var hasFilling = false
    /// The first list leads to the video where it says that the second list is
    var isSecondListMoved = false
    /// Positions in the first list that nobody updated, for the identifiers of the elements
    var oldPositions: [Int: Int] = [:]
    /// How often the first list names each element
    var entryCount = 1
    var video: [UInt8] = [1, 2, 3]

    static let any: Gen<MatroskaFile> = Gen { tc in
        var file = MatroskaFile()
        file.hasUnknownSizes = try tc.draw(.bool(probability: 0.3), named: "has unknown sizes")
        // After video of unknown size nothing can be found
        if !file.hasUnknownSizes {
            file.tagsPlace = try tc.draw(.element(of: Place.allCases), named: "tags place")
            file.isInformationAfterVideo = try tc.draw(
                .bool(probability: 0.3), named: "is information after video")
        }
        file.hasFilling = try tc.draw(.bool(), named: "has filling")
        file.video = try tc.draw(.bytes(count: 0...50), named: "video")
        file.entryCount = try tc.draw(.int(in: 1...3), named: "entry count")
        return file
    }

    private static func list(_ places: [(identifier: Int, position: Int)]) -> [UInt8] {
        element(
            0x114D_9B74,
            places.flatMap { place in
                element(
                    0x4DBB,
                    element(0x53AB, big(place.identifier, 4))
                        + element(0x53AC, big(place.position, 6)))
            })
    }

    func bytes(information: [UInt8], tags: [UInt8]) -> [UInt8] {
        let information = (0x1549_A966, element(0x1549_A966, information))
        let tags = (0x1254_C367, element(0x1254_C367, tags))
        let filling = hasFilling ? element(0xEC, [0, 0, 0], width: 1) : []
        let tracks = element(0x1654_AE6B, [])
        let cluster =
            hasUnknownSizes
            ? big(0x1F43_B675, 4) + [0xFF] + video : element(0x1F43_B675, video)

        let before =
            (isInformationAfterVideo ? [] : [information])
            + (tagsPlace == .beforeVideo ? [tags] : [])
        let after =
            (isInformationAfterVideo ? [information] : [])
            + (tagsPlace == .beforeVideo ? [] : [tags])

        // Every position has six bytes, so a list is as long as its count of places says
        let hasSecond = tagsPlace == .inSecondList
        let places = Array(
            repeating: [information.0, 0x1654_AE6B, hasSecond ? 0x114D_9B74 : tags.0],
            count: entryCount
        ).flatMap(\.self)
        let first = Self.list(places.map { ($0, 0) }).count
        var positions: [Int: Int] = [:]
        var body: [UInt8] = []
        for (identifier, bytes) in before {
            body += filling
            positions[identifier] = first + body.count
            body += bytes
        }
        positions[0x1654_AE6B] = first + body.count
        body += tracks + cluster + cluster
        for (identifier, bytes) in after {
            positions[identifier] = first + body.count
            body += bytes
        }
        if hasSecond {
            let video = (positions[0x1654_AE6B] ?? 0) + tracks.count
            positions[0x114D_9B74] = isSecondListMoved ? video : first + body.count
            body += Self.list([(tags.0, positions[tags.0] ?? 0)])
        }
        positions.merge(oldPositions) { _, old in old }
        let segment = Self.list(places.map { ($0, positions[$0] ?? 0) }) + body
        let header = element(0x1A45_DFA3, element(0x4282, Array("matroska".utf8), width: 1))
        return header
            + (hasUnknownSizes
                ? big(0x1853_8067, 4) + [0x01] + [UInt8](repeating: 0xFF, count: 7) + segment
                : element(0x1853_8067, segment))
    }

    /// The tags at one level, or at none
    static func tag(
        level: Int?, targets: [UInt8] = [], _ values: [(name: String, text: String)]
    ) -> [UInt8] {
        let level = level.map { element(0x68CA, big($0, 1), width: 1) } ?? []
        return element(
            0x7373,
            element(0x63C0, level + targets, width: 2)
                + values.flatMap { value in
                    element(
                        0x67C8,
                        element(0x45A3, Array(value.name.utf8))
                            + element(0x4487, Array(value.text.utf8)), width: 4)
                })
    }
}

#endif
