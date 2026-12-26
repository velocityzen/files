import FP
import Foundation
import MediaBytes

/// One named value of an ID3v2 tag
struct ID3v2Frame {
    let name: String
    private let layout: ID3v2Layout
    private let flags: UInt8
    private let content: ByteSection

    /// The frames up to the end, or up to the zeros that fill the rest
    static func all(in frames: ByteSection, _ layout: ID3v2Layout) -> Result<
        [ID3v2Frame], MediaTagsError
    > {
        unfold(from: 0) { offset in
            guard frames.size - offset > layout.headerLength else {
                return .success(nil)
            }
            return frame(in: frames, at: offset, layout).map { frame in
                frame.map { ($0, offset + layout.headerLength + $0.content.size) }
            }
        }
    }

    /// The frame at `offset`, or nil if there is none
    private static func frame(in frames: ByteSection, at offset: Int, _ layout: ID3v2Layout)
        -> Result<ID3v2Frame?, MediaTagsError>
    {
        frames.read(at: offset, count: layout.headerLength).flatMap { header in
            Result.success(header.frameName(layout)).mapFound { name in
                size(of: header, in: frames, from: offset + layout.headerLength, layout)
                    .flatMap { frames.section(at: offset + layout.headerLength, count: $0) }
                    .map { content in
                        ID3v2Frame(
                            name: name, layout: layout,
                            flags: header.integer(UInt8.self, at: 9, .big) ?? 0, content: content)
                    }
            }
        }
    }

    // MARK: - Size

    private static func size(
        of header: Data, in frames: ByteSection, from start: Int, _ layout: ID3v2Layout
    ) -> Result<Int, MediaTagsError> {
        // In version 2.2 it takes three bytes, and before them is the last letter of the name
        let written =
            layout == .v22
            ? header.integer(UInt32.self, at: 2, .big).map { $0 & 0xFF_FFFF }
            : header.integer(UInt32.self, at: 4, .big)
        return Result.fromOptional(written, error: .damaged).flatMap { written in
            layout == .v24
                ? size(written, in: frames, from: start) : .success(Int(written))
        }
    }

    /// The size in version 2.4. Old versions of iTunes wrote it as version 2.3 does. The right
    /// one leads to another frame, to zeros or to the end.
    private static func size(_ written: UInt32, in frames: ByteSection, from start: Int) -> Result<
        Int, MediaTagsError
    > {
        let plain = Int(written)
        guard let size = written.synchsafe, size != plain else {
            return .success(plain)
        }
        return [size, plain]
            .firstValue { size in
                leadsOn(start + size, in: frames).map { $0 ? size : nil }
            }
            .map { $0 ?? size }
    }

    private static func leadsOn(_ offset: Int, in frames: ByteSection) -> Result<
        Bool, MediaTagsError
    > {
        guard offset < frames.size else {
            return .success(offset == frames.size)
        }
        return frames.read(at: offset, upTo: ID3v2Layout.v24.nameLength).map { bytes in
            bytes.frameName(.v24) != nil || bytes.allSatisfy { $0 == 0 }
        }
    }

    // MARK: - Text

    /// Nil for a frame that is compressed or encrypted, or has no text
    func text(_ header: ID3v2Header) -> Result<TagText?, MediaTagsError> {
        guard flags & (layout == .v24 ? 0x0C : 0xC0) == 0 else {
            return .success(nil)
        }
        // Bytes about the grouping, and in version 2.4 about the length, come first
        let grouping = flags & (layout == .v24 ? 0x40 : 0x20) != 0 ? 1 : 0
        let length = layout == .v24 && flags & 0x01 != 0 ? 4 : 0
        let isUnsynchronised = layout == .v24 && (header.isUnsynchronised || flags & 0x02 != 0)
        return content.section(from: grouping + length)
            .flatMap { $0.readAll() }
            .map { isUnsynchronised ? $0.synchronised : $0 }
            .map { TagText(name: name, text: Self.text($0)) }
    }

    /// The first text of a frame, after the byte that says its encoding
    private static func text(_ frame: Data) -> String? {
        let text = frame.dropFirst()
        return switch frame.first {
            case 0: text.text(.latin1)
            case 1, 2: utf16(text)
            case 3: text.text(.utf8)
            default: nil
        }
    }

    /// Without a mark for the order of the bytes, the first is the high one. A single byte at
    /// the end is half of a zero that some programs write.
    private static func utf16(_ bytes: Data) -> String? {
        let isLittle = bytes.starts(with: [0xFF, 0xFE])
        let units = bytes.dropFirst(isLittle || bytes.starts(with: [0xFE, 0xFF]) ? 2 : 0)
        return units.dropLast(units.count % 2).text(.utf16(isLittle ? .little : .big))
    }
}

extension Data {
    /// The capitals and digits at the start of a frame, or nil if there are other bytes
    fileprivate func frameName(_ layout: ID3v2Layout) -> String? {
        bytes(at: 0, count: layout.nameLength).flatMap { name in
            name.allSatisfy { (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) }
                ? String(decoding: name, as: UTF8.self) : nil
        }
    }
}
