import Foundation

/// Looks for the right item of a left path.
///
/// If the volume does not find the path, this also tries the other Unicode forms of the path. This
/// is necessary on Linux, where a volume finds a file only by the form of its own name. It does not
/// follow a symbolic link to a folder.
///
/// - Returns: The spelling with which the item was found, and the kind of the item, or `nil` if
///   there is none.
func lookUp(_ relativePath: String, in base: String) -> (spelling: String, kind: ItemKind?) {
    let kind = itemKind(at: joinPath(base, relativePath))
    guard kind == nil, !isASCII(relativePath) else {
        return (relativePath, kind)
    }
    let forms = [
        relativePath.precomposedStringWithCanonicalMapping,
        relativePath.decomposedStringWithCanonicalMapping,
    ]
    for form in forms where !form.unicodeScalars.elementsEqual(relativePath.unicodeScalars) {
        guard folders(of: form).allSatisfy({ itemKind(at: joinPath(base, $0)) == .folder }) else {
            continue
        }
        if let found = itemKind(at: joinPath(base, form)) {
            return (form, found)
        }
    }
    return (relativePath, nil)
}

/// Returns the relative path of a right item with the names that are stored on the volume.
///
/// The stored names can differ from the names that found the item in letter case or Unicode form.
/// Only macOS can report them. On Linux, this returns `spelling`.
func ownSpelling(
    of spelling: String, at path: String, in canonicalBase: String?, ignoresCase: Bool
) -> String {
    #if canImport(Darwin)
    if ignoresCase || !isASCII(spelling), let own = ownName(of: path, in: canonicalBase) {
        return own
    }
    #endif
    return spelling
}

/// Returns `true` if a path has only ASCII characters.
private func isASCII(_ path: String) -> Bool {
    path.utf8.allSatisfy { $0 < 0x80 }
}

/// Returns `true` if the volume of a folder ignores the letter case of names.
///
/// This is usual on macOS. On Linux, the result is always `false`.
func volumeIgnoresCase(at path: String) -> Bool {
    #if canImport(Darwin)
    return pathconf(path, _PC_CASE_SENSITIVE) != 1
    #else
    return false
    #endif
}

/// Returns the relative path of an item with the names that are stored on the volume.
///
/// The result is `nil` if the item is not in the folder or does not exist.
private func ownName(of path: String, in canonicalBase: String?) -> String? {
    guard let canonicalBase, let canonical = canonicalPath(path),
        canonical.hasPrefix(canonicalBase + "/")
    else {
        return nil
    }
    return String(canonical.dropFirst(canonicalBase.count + 1))
}
