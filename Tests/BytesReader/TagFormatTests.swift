import Foundation
import MediaSamples
import Testing

import Bytes
import FileType
@testable import BytesReader

@Suite("Tag formats")
struct TagFormatTests {
    /// Formats whose tags are their own name and the size of the file
    private static let formats = [
        format("JPEG", [.jpg]), format("HEIC", [.heic]),
    ]

    private static func format(
        _ name: String, _ types: Set<FileTypeExtension>
    ) -> TagFormat<String> {
        TagFormat(
            types: types,
            read: { file -> Result<String, ByteReaderError> in .success("\(name) \(file.size)") })
    }

    @Test("An extension counts if its most usual type is in the formats and in the group")
    func extensions() {
        #expect(
            fileExtensions(of: Self.formats, in: .image) == [
                "jpg", "jpeg", "jpe", "jfif", "heic", "heif", "hif", "heics", "heifs",
            ])
        #expect(fileExtensions(of: Self.formats, in: .audio).isEmpty)

        // The extension `asf` does not show whether a file is music or a video
        let both = [Self.format("Movie", [.mp4, .m4a]), Self.format("ASF", [.wma, .asf])]
        #expect(fileExtensions(of: both, in: .audio) == ["m4a", "m4r", "wma"])
        #expect(fileExtensions(of: both, in: .video) == ["mp4", "mpg4"])
    }

    @Test("The content chooses the format, whatever the name says")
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

    @Test("Content without a known type fails, also where the file is very short")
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

    @Test("A known type that is in none of the formats fails")
    func unsupported() {
        let canon = MediaSamples.path("Canon.jpg", .image)
        let formats = [Self.formats[1]]
        #expect(readTags(at: canon, in: formats) == .failure(.unsupportedFormat))
    }

    @Test("A file in memory gives the same result as a file on the disk")
    func inMemory() throws {
        let file = try Data(contentsOf: URL(filePath: MediaSamples.path("Canon.jpg", .image)))
        #expect(readTags(in: file, formats: Self.formats) == .success("JPEG 2697"))
        #expect(readTags(in: Data(), formats: Self.formats) == .failure(.unsupportedFormat))
    }

    @Test("A path that cannot be read gives the reason")
    func unreadable() throws {
        try withTemporaryDirectory { directory in
            let path = directory.path(percentEncoded: false)
            #expect(
                readTags(at: path + "none.jpg", in: Self.formats)
                    == .failure(.unreadable("no such file or directory")))
            #expect(
                readTags(at: path + "a.jpg\0b", in: Self.formats)
                    == .failure(.unreadable("its path contains a NUL character")))

            // The user root can read a file without permissions
            let locked = path + "locked.jpg"
            try Data("a".utf8).write(to: URL(filePath: locked))
            chmod(locked, 0)
            if geteuid() != 0 {
                #expect(
                    readTags(at: locked, in: Self.formats)
                        == .failure(.unreadable("permission denied")))
            }

            // Opening a pipe must not wait for a program that writes to it
            let pipe = path + "pipe.jpg"
            #expect(mkfifo(pipe, 0o600) == 0)
            #expect(throws: MediaTagsError.self) {
                try readTags(at: pipe, in: Self.formats).get()
            }
            #expect(throws: MediaTagsError.self) {
                try readTags(at: path, in: Self.formats).get()
            }
        }
    }

    @Test("The limit covers only the format's own reads")
    func limit() {
        let path = MediaSamples.path("Canon.jpg", .image)
        let oneRead = [
            TagFormat<Int>(
                types: [.jpg],
                read: { $0.read(at: 0, count: 600).map(\.count) })
        ]
        let cost = 600
        #expect(readTags(at: path, in: oneRead, limit: cost) == .success(600))
        #expect(readTags(at: path, in: oneRead, limit: cost - 1) == .failure(.readLimitExceeded))
    }
}
