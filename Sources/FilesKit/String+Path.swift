import Foundation

extension String {
    /// The path without its last component, as `NSString`'s `deletingLastPathComponent` gives
    /// it: "a/b" gives "a", "/a" gives "/", and "a" gives "". Foundation on Linux traps on a
    /// path of one character, such as "a", so this answers that case itself.
    var parentPath: String {
        // NSString ignores trailing slashes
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
