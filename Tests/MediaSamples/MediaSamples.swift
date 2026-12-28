import Foundation

/// The sample files that the tag tests read
package enum MediaSamples {
    package enum Kind: String, CaseIterable, Sendable {
        case image
        case raw
        case music
        case video
    }

    /// Where samples come from. Each folder has a README that says more.
    package enum Origin: String, CaseIterable, Sendable {
        /// Exact copies of ExifTool's own test files
        case exiftool
        /// Files with tags that were added for the tests
        case tagged
        /// Exact copies of TagLib's own test files, many of them damaged
        case taglib
        /// The headers of raw files from raw.pixls.us
        case pixls
    }

    /// The path of one sample, such as `Canon.jpg` of the images
    package static func path(_ name: String, _ kind: Kind, _ origin: Origin = .exiftool) -> String {
        path("\(origin.rawValue)/\(kind.rawValue)/\(name)")
    }

    /// The names of all samples of a kind, sorted
    package static func names(_ kind: Kind, _ origin: Origin = .exiftool) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: path("", kind, origin))
            .filter { !$0.hasPrefix(".") }
            .sorted()
    }

    /// The bytes of all samples of a kind, from every origin that has some
    package static func contents(_ kind: Kind) throws -> [Data] {
        try Origin.allCases
            .filter { FileManager.default.fileExists(atPath: path("", kind, $0)) }
            .flatMap { origin in try names(kind, origin).map { path($0, kind, origin) } }
            .map { try Data(contentsOf: URL(filePath: $0)) }
    }

    /// What another program reads from one sample
    package struct Expected: Sendable, CustomStringConvertible {
        /// As `exiftool/image/Canon.jpg`
        package let file: String
        package let values: [String: String]

        package var path: String { MediaSamples.path(file) }
        package var description: String { file }
    }

    /// What ExifTool reads from the samples of a kind, from the file that `expected.sh` writes
    package static func expected(_ kind: Kind) throws -> [Expected] {
        let data = try Data(contentsOf: URL(filePath: path("expected/\(kind.rawValue).json")))
        let files = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
        return files.compactMap { file in
            let values = file.mapValues { "\($0)" }
            return values["SourceFile"].map { Expected(file: $0, values: values) }
        }
    }

    private static func path(_ path: String) -> String {
        (Bundle.module.resourceURL ?? Bundle.module.bundleURL).appending(path: path)
            .path(percentEncoded: false)
    }
}
