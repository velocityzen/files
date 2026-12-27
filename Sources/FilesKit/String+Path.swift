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
