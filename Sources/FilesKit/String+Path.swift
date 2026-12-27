import Foundation

extension String {
    /// The path without its last component.
    ///
    /// For example, `a/b` gives `a`, `/a` gives `/`, and `a` gives an empty text. The result is the
    /// same as with `deletingLastPathComponent` of `NSString`. That property crashes on Linux for a
    /// path with one character, so this property handles that case itself.
    var parentPath: String {
        // NSString ignores slashes at the end
        guard let last = lastIndex(where: { $0 != "/" }) else {
            return isEmpty ? "" : "/"
        }
        // NSString counts UTF-16 code units
        if self[...last].utf16.count == 1 {
            return ""
        }
        return (self as NSString).deletingLastPathComponent
    }
}

/// Returns all parent folders of a relative path.
///
/// For example, `a/b/c.txt` gives `a` and `a/b`.
///
/// This looks for the byte of the slash. A slash and an accent at the start of the next name are
/// one `Character`, so a search for the character `/` does not find this slash.
func folders(of path: String) -> [String] {
    path.utf8.indices.filter { path.utf8[$0] == UInt8(ascii: "/") }.map { String(path[..<$0]) }
}

/// Returns a form of a path that is the same for all letter cases.
func caseFolded(_ path: String) -> String {
    path.folding(options: .caseInsensitive, locale: nil)
}
