import Foundation

/// Returns a text for the user that explains why a file or a folder cannot be read.
///
/// The privacy settings of macOS can block a file although its permissions are correct. In that
/// case, the text tells the user which system setting to change.
///
/// - Parameter error: The error from the attempt to read the item.
func readingProblem(_ error: any Error) -> String {
    #if os(macOS)
    let isBlocked = ([error] + (error as NSError).underlyingErrors).contains { error in
        let error = error as NSError
        return error.domain == NSPOSIXErrorDomain && error.code == Int(EPERM)
    }
    if isBlocked {
        return "macOS blocks this program, whatever the rights of the file are. Allow your"
            + " terminal app in System Settings, Privacy & Security, under Files and Folders"
            + " or Full Disk Access"
    }
    #endif
    return FileSystemError.Reason(error).description
}

/// Reads the text of a `.files` or `.filesignore` file.
///
/// The result is `nil` if there is no file. It is also `nil` for a directory, because people also
/// use the name `.files` for a folder with the settings of other programs.
///
/// If the folder of the file cannot be read, the result is an error. The file can contain settings
/// that prevent the loss of files, so a command must not run without them.
///
/// - Parameter path: The path of the file.
@concurrent
func settingsText(at path: String) async -> Result<String?, SettingError> {
    func unreadable(_ reason: String) -> SettingError {
        SettingError(problem: .unreadable(reason), source: .file(path, line: nil), text: "")
    }
    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
        isDirectory.boolValue
    {
        return .success(nil)
    }
    switch Result(catching: { try Data(contentsOf: URL(filePath: path)) }) {
        case .success(let data):
            return Result.fromOptional(
                String(data: data, encoding: .utf8), error: unreadable("it is not UTF-8 text")
            )
            // Foundation does not remove the byte order mark on all platforms
            .map { $0.hasPrefix("\u{FEFF}") ? String($0.dropFirst()) : $0 }
        case .failure(let error):
            return switch FileSystemError.Reason(error) {
                case .notFound, .notADirectory: .success(nil)
                default: .failure(unreadable(readingProblem(error)))
            }
    }
}
