import Foundation

/// A folder for the files of one test, removed when it ends
package func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
    let directory = URL.temporaryDirectory.appending(path: "media-tags-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}
