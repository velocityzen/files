import Foundation

/// A FLAC file with nothing in it but tags
struct Song {
    var album: String?
    var albumArtist: String?
    var track: Int?
    var disc: Int?
    var discs: Int?

    var data: Data {
        let comments = [
            album.map { "ALBUM=\($0)" }, albumArtist.map { "ALBUMARTIST=\($0)" },
            track.map { "TRACKNUMBER=\($0)" }, disc.map { "DISCNUMBER=\($0)" },
            discs.map { "DISCTOTAL=\($0)" },
        ].compactMap(\.self)
        let body =
            Self.number(0) + Self.number(comments.count)
            + comments.reduce(into: Data()) { data, comment in
                data += Self.number(comment.utf8.count) + Data(comment.utf8)
            }
        // The last block, and of the kind that has tags
        let header = [0x84] + withUnsafeBytes(of: UInt32(body.count).bigEndian) { $0.dropFirst() }
        return Data("fLaC".utf8) + Data(header) + body
    }

    private static func number(_ value: Int) -> Data {
        withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) }
    }
}
