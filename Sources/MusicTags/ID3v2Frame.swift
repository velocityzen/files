import BytesReader
import FP
import Foundation

/// One frame of an ID3v2 tag, which has a name and a value.
struct ID3v2Frame {
    /// The name of the frame, such as `TIT2` for the title.
    let name: String
    private let layout: ID3v2Layout
    private let flags: UInt8
    private let content: ByteSection

    /// Lists the frames of a tag. This reads only the headers of the frames.
    ///
    /// The list ends at the end of the tag or at the zeros that fill the rest of it.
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

    /// Reads the header of the frame at `offset`, or returns `nil` if no frame is there.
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

    /// Returns the size of the content of a frame, in bytes.
    ///
    /// - Parameters:
    ///   - header: The header of the frame.
    ///   - frames: The part of the tag that contains all frames.
    ///   - start: The offset of the content of the frame.
    ///   - layout: The layout of the version.
    private static func size(
        of header: Data, in frames: ByteSection, from start: Int, _ layout: ID3v2Layout
    ) -> Result<Int, MediaTagsError> {
        // In version 2.2 the size has three bytes, and the last letter of the name is before them
        let written =
            layout == .v22
            ? header.integer(UInt32.self, at: 2, .big).map { $0 & 0xFF_FFFF }
            : header.integer(UInt32.self, at: 4, .big)
        return Result.fromOptional(written, error: .damaged).flatMap { written in
            layout == .v24
                ? size(written, in: frames, from: start) : .success(Int(written))
        }
    }

    /// Returns the size of the content of a frame in version 2.4.
    ///
    /// Version 2.4 stores the size as a synchsafe number, but old versions of iTunes wrote a plain
    /// number, as in version 2.3. This tries both. The correct size ends at another frame, at the
    /// zeros after the last frame, or at the end of the tag.
    private static func size(_ written: UInt32, in frames: ByteSection, from start: Int) -> Result<
        Int, MediaTagsError
    > {
        let plain = Int(written)
        guard let size = written.synchsafe, size != plain else {
            return .success(plain)
        }
        return [size, plain]
            .firstValue { size in
                isFrameBoundary(start + size, in: frames).map { $0 ? size : nil }
            }
            .map { $0 ?? size }
    }

    /// Finds out whether a frame can end at an offset.
    private static func isFrameBoundary(_ offset: Int, in frames: ByteSection) -> Result<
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

    /// Reads the text of the frame.
    ///
    /// - Parameter header: The header of the tag.
    /// - Returns: The text, or `nil` if the frame is empty, compressed or encrypted.
    func text(_ header: ID3v2Header) -> Result<TagText?, MediaTagsError> {
        guard flags & (layout == .v24 ? 0x0C : 0xC0) == 0 else {
            return .success(nil)
        }
        // One byte for a group, and in version 2.4 four bytes for a length, can come first
        let grouping = flags & (layout == .v24 ? 0x40 : 0x20) != 0 ? 1 : 0
        let length = layout == .v24 && flags & 0x01 != 0 ? 4 : 0
        let isUnsynchronized = layout == .v24 && (header.isUnsynchronized || flags & 0x02 != 0)
        return content.section(from: grouping + length)
            .flatMap { $0.readAll() }
            .map { isUnsynchronized ? $0.synchronized : $0 }
            .map { TagText(name: name, text: Self.text($0)) }
    }

    /// Decodes the first text of a frame. The first byte says which encoding the text has.
    private static func text(_ frame: Data) -> String? {
        let text = frame.dropFirst()
        return switch frame.first {
            case 0: text.text(.latin1)
            case 1, 2: utf16(text)
            case 3: text.text(.utf8)
            default: nil
        }
    }

    /// Decodes UTF-16 text.
    ///
    /// If there is no byte order mark, the text is big-endian. Some programs write a single zero
    /// byte after the text, which is ignored.
    private static func utf16(_ bytes: Data) -> String? {
        let isLittle = bytes.starts(with: [0xFF, 0xFE])
        let units = bytes.dropFirst(isLittle || bytes.starts(with: [0xFE, 0xFF]) ? 2 : 0)
        return units.dropLast(units.count % 2).text(.utf16(isLittle ? .little : .big))
    }
}

extension Data {
    /// The name at the start of a frame.
    ///
    /// Some old programs write the names of version 2.2 in later versions, with a zero or a space
    /// after the three letters. The value is then the short name.
    ///
    /// The value is `nil` if a byte is not an uppercase letter or a digit, because then no frame
    /// starts here.
    fileprivate func frameName(_ layout: ID3v2Layout) -> String? {
        bytes(at: 0, count: layout.nameLength).flatMap { name in
            let isShort = layout != .v22 && (name.last == 0 || name.last == 0x20)
            let name = isShort ? name.dropLast() : name
            return name.allSatisfy { (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) }
                ? String(decoding: name, as: UTF8.self) : nil
        }
    }
}
