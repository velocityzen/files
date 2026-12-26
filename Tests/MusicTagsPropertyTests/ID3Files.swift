// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import MediaFuzzing

/// An ID3v2 tag in one of the many ways to write it
struct ID3Tag: Sendable {
    struct Frame: Sendable {
        var name: String
        var content: [UInt8]
        var isGrouped = false
        /// Says how long it is, in version 2.4
        var hasLength = false
    }

    var version: Int
    var frames: [Frame]
    var isUnsynchronised = false
    var hasExtendedHeader = false
    var hasFooter = false
    /// Sizes of version 2.4 written as in 2.3, which old versions of iTunes did
    var hasPlainSizes = false
    var padding = 0

    static func synchsafe(_ value: Int) -> [UInt8] {
        [21, 14, 7, 0].map { UInt8(value >> $0 & 0x7F) }
    }

    /// A zero after each 255 that would look like the start of sound with the byte after it,
    /// that has a zero after it already, or that is the last byte
    static func unsynchronised(_ bytes: [UInt8]) -> [UInt8] {
        zip(bytes, bytes.dropFirst() + [0]).flatMap { byte, next in
            byte == 255 && (next == 0 || next >= 0xE0) ? [byte, 0] : [byte]
        }
    }

    private func bytes(_ frame: Frame) -> [UInt8] {
        let name = Array(frame.name.utf8)
        let group: [UInt8] = frame.isGrouped ? [5] : []
        switch version {
            case 2: return name + big(frame.content.count, 3) + frame.content
            case 3:
                let content = group + frame.content
                return name + big(content.count, 4) + [0, frame.isGrouped ? 0x20 : 0] + content
            default:
                let length = frame.hasLength ? Self.synchsafe(frame.content.count) : []
                let content =
                    group + length
                    + (isUnsynchronised ? Self.unsynchronised(frame.content) : frame.content)
                let flags: UInt8 =
                    (frame.isGrouped ? 0x40 : 0) | (frame.hasLength ? 0x01 : 0)
                    | (isUnsynchronised ? 0x02 : 0)
                let size =
                    hasPlainSizes ? big(content.count, 4) : Self.synchsafe(content.count)
                return name + size + [0, flags] + content
        }
    }

    var bytes: [UInt8] {
        let extended: [UInt8] =
            switch version {
                case 3 where hasExtendedHeader: big(6, 4) + [0, 0, 0, 0, 0, 0]
                case 4 where hasExtendedHeader: Self.synchsafe(6) + [1, 0]
                default: []
            }
        let plain = extended + frames.flatMap(bytes) + [UInt8](repeating: 0, count: padding)
        let content = isUnsynchronised && version < 4 ? Self.unsynchronised(plain) : plain
        let hasFooter = hasFooter && version == 4
        let flags: UInt8 =
            (isUnsynchronised ? 0x80 : 0) | (extended.isEmpty ? 0 : 0x40) | (hasFooter ? 0x10 : 0)
        let header = [UInt8(version), 0, flags] + Self.synchsafe(content.count)
        let footer = hasFooter ? Array("3DI".utf8) + header : []
        return Array("ID3".utf8) + header + content + footer
    }
}

/// The 128 bytes at the end of an MP3 file
struct ID3v1Tag: Sendable {
    var title: [UInt8]
    var year: String
    var track: UInt8
    var genre: UInt8

    var bytes: [UInt8] {
        let field = { (text: [UInt8], count: Int) in
            Array(text.prefix(count)) + [UInt8](repeating: 0, count: max(0, count - text.count))
        }
        return Array("TAG".utf8) + field(title, 30) + field([], 60) + field(Array(year.utf8), 4)
            + field(Array("comment".utf8), 28) + [0, track, genre]
    }
}

/// The start of MP3 sound
let sound: [UInt8] = [0xFF, 0xFB, 0x90, 0x64, 0, 1, 2, 3]

/// The chunks of WAV and AIFF
enum ChunkFile {
    static func chunk(_ name: String, _ content: [UInt8], isBig: Bool = false) -> [UInt8] {
        Array(name.utf8) + (isBig ? big(content.count, 4) : little(content.count, 4)) + content
            + [UInt8](repeating: 0, count: content.count % 2)
    }

    static func wav(_ chunks: [(String, [UInt8])]) -> [UInt8] {
        chunk("RIFF", Array("WAVE".utf8) + chunks.flatMap { chunk($0, $1) })
    }

    static func aiff(_ chunks: [(String, [UInt8])]) -> [UInt8] {
        chunk(
            "FORM", Array("AIFF".utf8) + chunks.flatMap { chunk($0, $1, isBig: true) },
            isBig: true)
    }
}

#endif
