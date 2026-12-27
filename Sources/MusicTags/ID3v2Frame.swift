import Bytes
import BytesReader
import FP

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
        [ID3v2Frame], ByteReaderError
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
        -> Result<ID3v2Frame?, ByteReaderError>
    {
        frames.decode(at: offset, upTo: layout.headerLength) { ID3v2FrameHeader($0, layout) }
            .mapFound { header in
                let start = offset + layout.headerLength
                return size(of: header, in: frames, from: start, layout)
                    .flatMap { size in frames.section(at: start, count: size) }
                    .map { content in
                        ID3v2Frame(
                            name: header.name, layout: layout, flags: header.flags,
                            content: content)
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
        of header: ID3v2FrameHeader, in frames: ByteSection, from start: Int, _ layout: ID3v2Layout
    ) -> Result<Int, ByteReaderError> {
        layout == .v24
            ? size(header.writtenSize, in: frames, from: start)
            : .success(Int(header.writtenSize))
    }

    /// Returns the size of the content of a frame in version 2.4.
    ///
    /// Version 2.4 stores the size as a synchsafe number, but old versions of iTunes wrote a plain
    /// number, as in version 2.3. This tries both. The correct size ends at another frame, at the
    /// zeros after the last frame, or at the end of the tag.
    private static func size(_ written: UInt32, in frames: ByteSection, from start: Int) -> Result<
        Int, ByteReaderError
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
        Bool, ByteReaderError
    > {
        guard offset < frames.size else {
            return .success(offset == frames.size)
        }
        return frames.decode(at: offset, upTo: ID3v2Layout.v24.nameLength) { bytes in
            bytes.frameName(.v24) != nil || bytes.isZero
        }
    }

    // MARK: - Text

    /// Reads the text of the frame.
    ///
    /// - Parameter header: The header of the tag.
    /// - Returns: The text, or `nil` if the frame is empty, compressed or encrypted.
    func text(_ header: ID3v2Header) -> Result<TagText?, ByteReaderError> {
        guard flags & (layout == .v24 ? 0x0C : 0xC0) == 0 else {
            return .success(nil)
        }
        // One byte for a group, and in version 2.4 four bytes for a length, can come first
        let grouping = flags & (layout == .v24 ? 0x40 : 0x20) != 0 ? 1 : 0
        let length = layout == .v24 && flags & 0x01 != 0 ? 4 : 0
        let isUnsynchronized = layout == .v24 && (header.isUnsynchronized || flags & 0x02 != 0)
        return content.section(from: grouping + length).flatMap { value in
            value.decode { bytes in
                guard isUnsynchronized else {
                    return TagText(name: name, text: Self.text(bytes))
                }
                let bytes = bytes.synchronized
                return TagText(name: name, text: Self.text(bytes.span.bytes))
            }
        }
    }

    /// Decodes the first text of a frame. The first byte says which encoding the text has.
    private static func text(_ frame: RawSpan) -> String? {
        let text = frame.extracting(droppingFirst: 1)
        return switch frame.byte(at: 0) {
            case 0: text.text(encoding: .isoLatin1)
            // Some programs write a single zero byte after the text, which is ignored
            case 1, 2:
                text.extracting(droppingLast: text.byteCount % 2).text(encoding: .utf16)
            case 3: text.text(encoding: .utf8)
            default: nil
        }
    }
}

/// The header of a frame.
private struct ID3v2FrameHeader {
    /// The name of the frame.
    let name: String
    /// The size of the content as the file has it. Version 2.4 stores it in a different way.
    let writtenSize: UInt32
    /// The flags that say how the content is stored. Version 2.2 has none.
    let flags: UInt8

    /// Decodes a header. The result is `nil` if no frame starts with the bytes.
    init?(_ bytes: RawSpan, _ layout: ID3v2Layout) {
        // In version 2.2 the size has three bytes, and the last letter of the name is before them
        let size =
            layout == .v22
            ? bytes.integer(UInt32.self, at: 2, order: .bigEndian).map { $0 & 0xFF_FFFF }
            : bytes.integer(UInt32.self, at: 4, order: .bigEndian)
        guard let name = bytes.frameName(layout), let size else {
            return nil
        }
        self.name = name
        self.writtenSize = size
        self.flags = bytes.byte(at: 9) ?? 0
    }
}

extension RawSpan {
    /// The name at the start of a frame.
    ///
    /// Some old programs write the names of version 2.2 in later versions, with a zero or a space
    /// after the three letters. The value is then the short name.
    ///
    /// The value is `nil` if a byte is not an uppercase letter or a digit, because then no frame
    /// starts here.
    fileprivate func frameName(_ layout: ID3v2Layout) -> String? {
        guard let last = byte(at: layout.nameLength - 1) else {
            return nil
        }
        let isShort = layout != .v22 && (last == 0 || last == 0x20)
        let name = extracting(first: isShort ? 3 : layout.nameLength)
        let isName = name.byteOffsets.allSatisfy { offset in
            (0x30...0x39).contains(name[offset]) || (0x41...0x5A).contains(name[offset])
        }
        return isName ? name.text(encoding: .utf8) : nil
    }
}
