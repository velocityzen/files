import Foundation
import MediaSamples
import Testing

import Bytes
@testable import BytesReader

@Suite("Tag formats")
struct TagFormatTests {
    /// Formats whose tags are their own name and the size of the file
    private static let formats = [
        format("JPEG", ["jpg", "jpeg"], [0xFF, 0xD8], at: 0),
        format("HEIC", ["heic"], Array("ftyp".utf8), at: 4),
    ]

    private static func format(
        _ name: String, _ extensions: Set<String>, _ signature: [UInt8], at offset: Int
    ) -> TagFormat<String> {
        TagFormat(
            fileExtensions: extensions,
            recognizes: { $0.extracting(droppingFirst: offset).starts(with: signature) },
            read: { file -> Result<String, ByteReaderError> in .success("\(name) \(file.size)") })
    }

    @Test("The extensions are those of all formats")
    func extensions() {
        #expect(fileExtensions(of: Self.formats) == ["jpg", "jpeg", "heic"])
    }

    @Test("The first bytes choose the format, whatever the name says")
    func choosing() throws {
        let canon = MediaSamples.path("Canon.jpg", .image)
        #expect(readTags(at: canon, in: Self.formats) == .success("JPEG 2697"))

        try withTemporaryDirectory { directory in
            let misnamed = directory.appending(path: "IMG_0001.jpg")
            try FileManager.default.copyItem(
                at: URL(filePath: MediaSamples.path("QuickTime.heic", .image)), to: misnamed)
            let path = misnamed.path(percentEncoded: false)
            #expect(readTags(at: path, in: Self.formats) == .success("HEIC 623"))
        }
    }

    @Test("Content in no format fails, also where the file is shorter than a signature")
    func unrecognized() throws {
        try withTemporaryDirectory { directory in
            for content in ["", "\u{1}", "plain text"] {
                let file = directory.appending(path: "a.jpg")
                try Data(content.utf8).write(to: file)
                #expect(
                    readTags(at: file.path(percentEncoded: false), in: Self.formats)
                        == .failure(.unsupportedFormat))
            }
        }
    }

    @Test("A format can fail because it does not support what it found in the file")
    func unsupported() {
        let format = TagFormat<String>(
            fileExtensions: ["jpg"], recognizes: { _ in true },
            read: { _ -> Result<String, MediaTagsError> in .failure(.unsupportedFormat) })
        let canon = MediaSamples.path("Canon.jpg", .image)
        #expect(readTags(at: canon, in: [format]) == .failure(.unsupportedFormat))
    }

    @Test("The limit covers the signature and the format's own reads together")
    func limit() {
        let path = MediaSamples.path("Canon.jpg", .image)
        let twoReads = [
            TagFormat<Int>(
                fileExtensions: ["jpg"], recognizes: { _ in true },
                read: { $0.read(at: 0, count: 600).map(\.count) })
        ]
        let cost = ByteReader.minimumCost + 600
        #expect(readTags(at: path, in: twoReads, limit: cost) == .success(600))
        #expect(readTags(at: path, in: twoReads, limit: cost - 1) == .failure(.readLimitExceeded))
    }
}
