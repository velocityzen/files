import Foundation

/// The text that the name of each temporary file contains.
///
/// It identifies a file that an interrupted command did not delete.
let temporaryFileMarker = ".files-tmp"

/// The name of a temporary file, such as `.<UUID>.1a2b3c4d-501.files-tmp.flac`.
///
/// The name is hidden. It has these parts:
///
/// - A random identifier.
/// - The computer and the process that write the file. A later command can then find out whether the
///   process still runs.
/// - ``temporaryFileMarker``.
/// - The extension of the destination, because `AVAudioFile` uses the extension to choose the
///   format. It is missing if it is too long.
///
/// It does not have the name of the destination, which can already have the maximum length.
enum TemporaryFileName {
    /// Makes a new name.
    static func make(fileExtension: String = "") -> String {
        let name = ".\(UUID().uuidString).\(computer)-\(getpid())\(temporaryFileMarker)"
        let fits = name.utf8.count + 1 + fileExtension.utf8.count <= Int(NAME_MAX)
        return fileExtension.isEmpty || !fits ? name : "\(name).\(fileExtension)"
    }

    /// The age at which a file is abandoned if its process is not known, in seconds.
    static let maximumAge: TimeInterval = 24 * 60 * 60

    /// Returns `true` if no command writes to a temporary file any more.
    ///
    /// This is true if its process does not run now. A process on a different computer is not known,
    /// for example on a network volume. The same is true for a file from an earlier version, whose
    /// name has no process. Such a file is abandoned one day after its last change.
    static func isAbandoned(_ name: String, at path: String, now: Date = Date()) -> Bool {
        guard name.contains(temporaryFileMarker), let match = name.wholeMatch(of: pattern),
            itemKind(at: path) == .file
        else {
            return false
        }
        if let owner = match.output.1, owner == computer, let process = match.output.2 {
            // The signal 0 does nothing. It only finds out whether the process exists
            return pid_t(process).map { kill($0, 0) == -1 && errno == ESRCH } ?? false
        }
        return lastChange(at: path).map { now.timeIntervalSince($0) > maximumAge } ?? false
    }

    private static var pattern: Regex<(Substring, Substring?, Substring?)> {
        /\.[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}(?:\.([0-9a-f]{8})-([0-9]+))?\.files-tmp(?:\..+)?/
    }

    /// A short code for the name of this computer.
    static let computer: String = {
        var name = [CChar](repeating: 0, count: 256)
        gethostname(&name, name.count - 1)
        // The FNV-1a function. `Hasher` gives a different number in each process
        let hash = name.prefix { $0 != 0 }.reduce(UInt32(2_166_136_261)) { hash, byte in
            (hash ^ UInt32(UInt8(bitPattern: byte))) &* 16_777_619
        }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: 8 - digits.count) + digits
    }()

    /// The time at which the content or the attributes of a file changed.
    ///
    /// This is not the modification date, because a copy gets the modification date of its source.
    private static func lastChange(at path: String) -> Date? {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            return nil
        }
        #if canImport(Darwin)
        return Date(timeIntervalSince1970: TimeInterval(info.st_ctimespec.tv_sec))
        #else
        return Date(timeIntervalSince1970: TimeInterval(info.st_ctim.tv_sec))
        #endif
    }
}

/// Deletes the temporary files in a folder that an interrupted command did not delete.
///
/// This does not look into subfolders. If a file cannot be deleted, it stays, and nothing else
/// happens.
func removeAbandonedFiles(in folder: String) {
    var names: [String] = []
    _ = listItems(in: folder) { name, _, _ in
        // Most names do not start with a dot, and a string for each of them needs time
        if name.first == UInt8(ascii: ".") {
            names.append(String(decoding: name, as: UTF8.self))
        }
        return true
    }
    for name in names {
        let path = joinPath(folder, name)
        if TemporaryFileName.isAbandoned(name, at: path) {
            _ = unlink(path)
        }
    }
}
