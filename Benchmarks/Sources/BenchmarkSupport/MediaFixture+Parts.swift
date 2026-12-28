import Foundation

// These files have many parts without a tag, to measure how long it takes to skip a part
extension MediaFixture {
    /// Makes a PNG file without EXIF and with `count` chunks of pixels.
    ///
    /// Each chunk has 8 KB, as in files from libpng.
    public static func png(pixelChunks count: Int) -> Data {
        let chunk = { (name: String, content: Data) in
            big(content.count) + Data(name.utf8) + content + Data(count: 4)
        }
        let pixels = chunk("IDAT", Data(count: 8_192))
        var file = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        file += chunk("IHDR", Data(count: 13))
        for _ in 0..<count {
            file += pixels
        }
        return file + chunk("IEND", Data())
    }

    /// Makes a HEIC file with `count` items for the parts of the image, and then the EXIF block.
    ///
    /// Phones write files of this form.
    public static func heic(otherItems count: Int) -> Data {
        let box = { (name: String, content: Data) in
            big(content.count + 8) + Data(name.utf8) + content
        }
        let short = { (value: Int) in Data(big(value).suffix(2)) }
        // The number of bytes to skip, and then a TIFF structure with the maker of the camera
        let exif =
            big(0) + Data("II*\0".utf8) + little(8) + [1, 0, 0x0F, 0x01, 2, 0] + little(4)
            + Data("Fun\0".utf8)
        let type = box("ftyp", Data("heic\0\0\0\0mif1heic".utf8))

        var names = Data(count: 4) + short(count + 1)
        for item in 1...count + 1 {
            let kind = item > count ? "Exif" : "hvc1"
            names += box("infe", [2, 0, 0, 0] + short(item) + [0, 0] + Data(kind.utf8) + [0])
        }
        // Offsets and lengths have four bytes. Each item has one piece, which is the EXIF block.
        let locations = { (offset: Int) in
            var locations = Data([0, 0, 0, 0, 0x44, 0]) + short(count + 1)
            for item in 1...count + 1 {
                locations +=
                    short(item) + [0, 0] + short(1) + big(offset) + big(exif.count)
            }
            return locations
        }
        let meta = { (offset: Int) in
            box("meta", Data(count: 4) + box("iinf", names) + box("iloc", locations(offset)))
        }
        let start = type.count + meta(0).count + 8
        return type + meta(start) + box("mdat", exif)
    }

    /// Makes an MP3 file with a title after `count` other ID3v2.4 frames of 100 bytes.
    public static func mp3(otherFrames count: Int) -> Data {
        var frames = Data()
        for number in 0..<count {
            let text = "OTHER\(number)\0" + String(repeating: "x", count: 90)
            frames += id3Frame("TXXX", Data([3]) + Data(text.utf8))
        }
        frames += id3Frame("TIT2", Data([3]) + Data("Title".utf8))
        return Data("ID3".utf8) + [4, 0, 0] + synchsafe(frames.count) + frames
            + Data([0xFF, 0xFB, 0x90, 0x64]) + Data(count: 1_000)
    }

    /// Makes an MP3 file with unsynchronized ID3v2.3 tags and a cover of 3 MB before the title.
    ///
    /// There is a zero after each byte of 255, as in files from old programs. The reader must
    /// remove all these zeros.
    public static func unsynchronizedMP3WithCover() -> Data {
        // Bytes that look random, as in a compressed picture, but are the same in each run
        var state: UInt32 = 1
        let cover = Data(
            (0..<3_000_000).map { _ in
                state = state &* 1_664_525 &+ 1_013_904_223
                return UInt8(state >> 24)
            })
        let frame = { (name: String, content: Data) in
            Data(name.utf8) + big(content.count) + [0, 0] + content
        }
        let frames = frame("APIC", cover) + frame("TIT2", Data([0]) + Data("Title".utf8))
        let written = Data(frames.flatMap { $0 == 255 ? [255, 0] : [$0] })
        return Data("ID3".utf8) + [3, 0, 0x80] + synchsafe(written.count) + written
            + Data([0xFF, 0xFB, 0x90, 0x64]) + Data(count: 1_000)
    }

    /// Makes an Ogg Vorbis file with a cover before the title. The cover is the text of a comment.
    public static func oggWithCover() -> Data {
        let cover = "METADATA_BLOCK_PICTURE=" + String(repeating: "A", count: 3_000_000)
        let packet = Data([3]) + Data("vorbis".utf8) + comments([cover, "TITLE=Title"]) + [1]
        var file = oggPage(Data([1]) + Data("vorbis".utf8) + Data(count: 23), isEnd: true)
        // The maximum size of a page
        let size = 255 * 255
        for start in stride(from: 0, to: packet.count, by: size) {
            file += oggPage(
                packet.dropFirst(start).prefix(size), isEnd: start + size >= packet.count)
        }
        return file
    }

    /// Makes one page with a part of a packet. The page has no checksum.
    private static func oggPage(_ content: Data, isEnd: Bool) -> Data {
        let full = [UInt8](repeating: 255, count: content.count / 255)
        let lengths = full + (isEnd ? [UInt8(content.count % 255)] : [])
        return Data("OggS".utf8) + Data(count: 10) + little(1) + Data(count: 8)
            + [UInt8(lengths.count)] + lengths + content
    }

    /// Makes an MKV file with eight tags for each of `count` tracks, and then the title.
    ///
    /// The program mkvmerge writes such tags.
    public static func mkv(taggedTracks count: Int) -> Data {
        let name = [0x45, 0xA3] as [UInt8]
        let text = [0x44, 0x87] as [UInt8]
        let value = { (key: String, content: String) in
            element(
                [0x67, 0xC8],
                element(name, Data(key.utf8)) + element(text, Data(content.utf8)))
        }
        let keys = [
            "BPS", "DURATION", "NUMBER_OF_FRAMES", "NUMBER_OF_BYTES", "_STATISTICS_WRITING_APP",
            "_STATISTICS_WRITING_DATE_UTC", "_STATISTICS_TAGS", "SOURCE_ID",
        ]
        let values = keys.map { value($0, "0123456789") }.reduce(Data(), +)
        var tags = Data()
        for track in 1...count {
            let targets = element([0x63, 0xC0], element([0x63, 0xC5], big(track)))
            tags += element([0x73, 0x73], targets + values)
        }
        tags += element([0x73, 0x73], element([0x63, 0xC0], Data()) + value("TITLE", "Title"))
        let segment =
            element([0x12, 0x54, 0xC3, 0x67], tags)
            + element([0x1F, 0x43, 0xB6, 0x75], Data(count: 1_000))
        let documentType = element([0x42, 0x82], Data("matroska".utf8))
        return element([0x1A, 0x45, 0xDF, 0xA3], documentType)
            + element([0x18, 0x53, 0x80, 0x67], segment)
    }

    /// Makes a Matroska element. Its length has one byte, or eight if it does not fit in one.
    private static func element(_ identifier: [UInt8], _ content: Data) -> Data {
        let length =
            content.count < 127
            ? Data([0x80 | UInt8(content.count)]) : [1, 0, 0, 0] + big(content.count)
        return identifier + length + content
    }

    /// Makes an MP4 file with its index at the end, after 1 MB of pictures.
    ///
    /// Cameras and most programs write files of this form. The index starts with `count` tracks of
    /// 100 KB, and the tags are after them. So each step of the reader is large.
    public static func mp4(indexedTracks count: Int) throws -> Data {
        let sample = try Data(contentsOf: URL(filePath: sample("tagged/video/MP4.mp4")))
        let box = { (name: String, content: Data) in
            big(content.count + 8) + Data(name.utf8) + content
        }
        guard let name = sample.range(of: Data("moov".utf8)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let size = sample[name.lowerBound - 4..<name.lowerBound].reduce(0) { $0 << 8 | Int($1) }
        let index = sample[name.upperBound..<name.lowerBound - 4 + size]
        let track = box("trak", Data(count: 100_000))
        let tracks = (0..<count).reduce(into: Data()) { tracks, _ in tracks += track }
        let type = sample.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        return sample.prefix(type) + box("mdat", Data(count: 1_000_000))
            + box("moov", tracks + index)
    }
}
