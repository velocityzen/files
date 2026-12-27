import Foundation

// MARK: - Attributes

/// Sets the permissions and the modification date of a file. Values that are `nil` do not change.
func setFileAttributes(_ attributes: FileAttributes, at path: String) -> Result<
    Void, FileSystemError
> {
    var values: [FileAttributeKey: Any] = [:]
    values[.posixPermissions] = attributes.posixPermissions
    values[.modificationDate] = attributes.modificationDate
    return perform(.setAttributes, path: path) { try $0.setAttributes(values, ofItemAtPath: path) }
}

/// Gives a copy all attributes of its source, but not its bytes.
///
/// On macOS, these are the permissions, the dates, the extended attributes such as the Finder tags,
/// the access control list and the flags such as "hidden". On Linux, these are the permissions and
/// the modification date. The result is the same as with `copyItem(at:to:)`.
func copyAttributes(of source: SourceFile, to copy: String) -> Result<Void, FileSystemError> {
    #if canImport(Darwin)
    copySystemAttributes(COPYFILE_METADATA, from: source.path, to: copy)
    #else
    setFileAttributes(source.attributes, at: copy)
    #endif
}

#if canImport(Darwin)
/// Copies some attributes with `copyfile`. This does not follow symbolic links.
private func copySystemAttributes(_ attributes: Int32, from source: String, to copy: String)
    -> Result<Void, FileSystemError>
{
    copyfile(source, copy, nil, copyfile_flags_t(attributes | COPYFILE_NOFOLLOW)) == 0
        ? .success(()) : .failure(posixFailure(.copy, path: source))
}
#endif

// MARK: - Protection

/// Removes the lock and the access control list of a temporary file.
///
/// Both can prevent that the file moves to its destination, and also that somebody deletes it. Use
/// `copyProtection(from:to:)` after the move.
func removeProtection(at path: String) -> Result<Void, FileSystemError> {
    #if canImport(Darwin)
    if let flags = lockedFlags(at: path), lchflags(path, flags & ~lockFlags) != 0 {
        return .failure(posixFailure(.setAttributes, path: path))
    }
    guard hasAccessControlList(path) else {
        return .success(())
    }
    guard let empty = acl_init(0) else {
        return .failure(posixFailure(.setAttributes, path: path))
    }
    defer { acl_free(UnsafeMutableRawPointer(empty)) }
    return acl_set_link_np(path, ACL_TYPE_EXTENDED, empty) == 0
        ? .success(()) : .failure(posixFailure(.setAttributes, path: path))
    #else
    return .success(())
    #endif
}

/// Gives a copy at its destination the lock and the access control list of its source.
func copyProtection(from source: String, to copy: String) -> Result<Void, FileSystemError> {
    #if canImport(Darwin)
    guard lockedFlags(at: source) != nil || hasAccessControlList(source) else {
        return .success(())
    }
    return copySystemAttributes(COPYFILE_SECURITY, from: source, to: copy)
    #else
    return .success(())
    #endif
}

#if canImport(Darwin)
/// The flags that prevent all changes to a file. Finder shows such a file as "Locked".
private let lockFlags = UInt32(UF_IMMUTABLE | UF_APPEND)

/// Returns all flags of a file if it is locked, or `nil` if it is not.
private func lockedFlags(at path: String) -> UInt32? {
    var info = stat()
    guard lstat(path, &info) == 0, info.st_flags & lockFlags != 0 else {
        return nil
    }
    return info.st_flags
}

/// Returns `true` if a file has an access control list.
private func hasAccessControlList(_ path: String) -> Bool {
    guard let list = acl_get_link_np(path, ACL_TYPE_EXTENDED) else {
        return false
    }
    acl_free(UnsafeMutableRawPointer(list))
    return true
}
#endif
