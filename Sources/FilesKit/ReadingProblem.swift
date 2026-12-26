import Foundation

/// Why a file or a folder can't be read, for a user. The privacy settings of macOS give another
/// error than the rights of a file do. Without a word about them, a user looks at the rights,
/// and finds nothing wrong there.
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

/// The text of a `.files` or a `.filesignore`, or nil if there is none. A directory is none:
/// `.files` is also a usual name for a folder of settings of other programs. If nobody can say
/// whether there is one, because its folder is closed, that is an error too: a run without the
/// settings and patterns in it could do what they forbid.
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
            // Foundation keeps a byte order mark on some platforms
            .map { $0.hasPrefix("\u{FEFF}") ? String($0.dropFirst()) : $0 }
        case .failure(let error):
            return switch FileSystemError.Reason(error) {
                case .notFound, .notADirectory: .success(nil)
                default: .failure(unreadable(readingProblem(error)))
            }
    }
}
