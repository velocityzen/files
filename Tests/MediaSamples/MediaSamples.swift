import Foundation

/// The sample files that the tag tests read. `exiftool/README.md` says where they come from.
package enum MediaSamples {
    package enum Kind: String, CaseIterable, Sendable {
        case image
        case raw
        case music
        case video
    }

    /// The path of one sample, such as `Canon.jpg` of the images
    package static func path(_ name: String, _ kind: Kind) -> String {
        folder(kind).appending(path: name).path(percentEncoded: false)
    }

    /// The names of all samples of a kind, sorted
    package static func names(_ kind: Kind) throws -> [String] {
        try FileManager.default.contentsOfDirectory(
            atPath: folder(kind).path(percentEncoded: false)
        )
        .filter { !$0.hasPrefix(".") }
        .sorted()
    }

    private static func folder(_ kind: Kind) -> URL {
        (Bundle.module.resourceURL ?? Bundle.module.bundleURL)
            .appending(path: "exiftool").appending(path: kind.rawValue)
    }
}
