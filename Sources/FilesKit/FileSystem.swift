import FPBracket
import Foundation

/// The attributes of a file that a copy must keep.
struct FileAttributes: Sendable, Equatable {
    /// The size of the file, in bytes.
    var size: Int64
    var modificationDate: Date?
    /// The permission bits, such as `0o644`.
    var posixPermissions: Int?

    init(size: Int64, modificationDate: Date? = nil, posixPermissions: Int? = nil) {
        self.size = size
        self.modificationDate = modificationDate
        self.posixPermissions = posixPermissions
    }

    fileprivate init(_ info: stat) {
        #if canImport(Darwin)
        let modified = info.st_mtimespec
        #else
        let modified = info.st_mtim
        #endif
        self.size = Int64(info.st_size)
        self.modificationDate = Date(
            timeIntervalSince1970: TimeInterval(modified.tv_sec) + TimeInterval(modified.tv_nsec)
                / 1_000_000_000)
        self.posixPermissions = Int(info.st_mode & 0o7777)
    }
}

/// Creates an error from `errno`, after a call to the system failed.
func posixFailure(_ operation: FileSystemError.Operation, path: String) -> FileSystemError {
    FileSystemError(
        operation: operation, path: path,
        reason: FileSystemError.Reason(POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)))
}

/// Runs a function that uses `FileManager`, and converts its error to a ``FileSystemError``.
func perform<Success>(
    _ operation: FileSystemError.Operation,
    path: String,
    destination: String? = nil,
    _ body: (FileManager) throws -> Success
) -> Result<Success, FileSystemError> {
    Result { try body(FileManager.default) }
        .mapError {
            FileSystemError(
                operation: operation, path: path, destination: destination,
                reason: FileSystemError.Reason($0))
        }
}

// MARK: - Checks

/// Returns `true` if an item exists at the path. This follows symbolic links.
func fileExists(at path: String) -> Bool {
    FileManager.default.fileExists(atPath: path)
}

/// Returns `true` if a directory exists at the path. This follows symbolic links.
func directoryExists(at path: String) -> Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        && isDirectory.boolValue
}

/// Returns `true` if an item that is not a directory exists at the path. This follows symbolic
/// links.
func regularFileExists(at path: String) -> Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        && !isDirectory.boolValue
}

/// Returns `true` if the user can run the file at the path as a program.
func isExecutableFile(at path: String) -> Bool {
    FileManager.default.isExecutableFile(atPath: path)
}

// MARK: - Paths

/// Returns the absolute form of a path. A relative path starts at the working directory.
func absolutePath(_ path: String) -> String {
    URL(fileURLWithPath: path).path(percentEncoded: false)
}

/// Returns the path without symbolic links, `.` and `..`, or `nil` if there is no item at the path.
func canonicalPath(_ path: String) -> String? {
    guard let resolved = realpath(path, nil) else {
        return nil
    }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// Returns the path of an item in a directory.
///
/// The result is the same as with `appendingPathComponent` of `URL`. That method also reads the
/// disk to find out whether the item is a directory, which is slow for many paths.
func joinPath(_ directory: String, _ relativePath: String) -> String {
    directory.hasSuffix("/") ? directory + relativePath : directory + "/" + relativePath
}

/// The numbers that identify an item on its volume. Two paths of one item have the same identity.
struct ItemIdentity: Hashable {
    let device: UInt64
    let inode: UInt64
}

/// Returns the identity of the item at the path, or `nil` if there is none.
///
/// For a symbolic link, this is the identity of the link itself.
func itemIdentity(at path: String) -> ItemIdentity? {
    var info = stat()
    guard lstat(path, &info) == 0 else {
        return nil
    }
    return ItemIdentity(
        device: UInt64(truncatingIfNeeded: info.st_dev),
        inode: UInt64(truncatingIfNeeded: info.st_ino))
}

/// The kind of an item in a directory.
enum ItemKind {
    case file
    case folder
    /// A symbolic link, a named pipe, a socket or a device.
    case other
}

/// Returns the kind of the item at the path, or `nil` if there is none.
///
/// This does not follow symbolic links.
func itemKind(at path: String) -> ItemKind? {
    var info = stat()
    guard lstat(path, &info) == 0 else {
        return nil
    }
    switch info.st_mode & mode_t(S_IFMT) {
        case mode_t(S_IFREG): return .file
        case mode_t(S_IFDIR): return .folder
        default: return .other
    }
}

/// Lists the items in a folder.
///
/// - Parameters:
///   - folder: The path of the folder.
///   - body: A function that receives each item. Return `false` from it to stop the list. It
///     receives these values:
///     - The bytes of the name, as the volume stores them. They are valid only during the call.
///     - The kind of the item, or `nil` if the volume does not report it.
///     - The size of a file, or `nil` if the system does not report it, which is always the case
///       on Linux.
/// - Returns: `false` if the folder cannot be opened or read to its end.
func listItems(
    in folder: String, _ body: (Slice<UnsafeRawBufferPointer>, ItemKind?, Int64?) -> Bool
) -> Bool {
    #if canImport(Darwin)
    listItemsInBulk(in: folder, body)
    #else
    guard let directory = opendir(folder) else {
        return false
    }
    defer { closedir(directory) }
    while let entry = readdir(directory) {
        let kind: ItemKind? =
            switch Int(entry.pointee.d_type) {
                case Int(DT_REG): .file
                case Int(DT_DIR): .folder
                case Int(DT_LNK), Int(DT_FIFO), Int(DT_SOCK), Int(DT_CHR), Int(DT_BLK): .other
                default: nil
            }
        let goOn = withUnsafeBytes(of: entry.pointee.d_name) { bytes in
            body(bytes.prefix { $0 != 0 }, kind, nil)
        }
        if !goOn {
            break
        }
    }
    return true
    #endif
}

#if canImport(Darwin)
/// Lists the items in a folder with `getattrlistbulk`.
///
/// This call gives the name, the kind and the size of many items at once, so it is not necessary to
/// call `lstat` for each file. An entry in its buffer contains these values in this order, each at
/// a multiple of four bytes:
///
/// 1. The length of the entry.
/// 2. The set of attributes that the entry has.
/// 3. The attributes of that set: the error, the name, the kind and the size.
private func listItemsInBulk(
    in folder: String, _ body: (Slice<UnsafeRawBufferPointer>, ItemKind?, Int64?) -> Bool
) -> Bool {
    let descriptor = open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard descriptor >= 0 else {
        return false
    }
    defer { close(descriptor) }
    var request = attrlist()
    request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    request.commonattr =
        attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME)
        | attrgroup_t(ATTR_CMN_ERROR) | attrgroup_t(ATTR_CMN_OBJTYPE)
    request.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)
    let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 32 * 1024, alignment: 8)
    defer { buffer.deallocate() }
    guard let start = buffer.baseAddress else {
        return false
    }
    while true {
        let count = getattrlistbulk(descriptor, &request, start, buffer.count, 0)
        guard count > 0 else {
            return count == 0
        }
        var entry = UnsafeRawPointer(start)
        for _ in 0..<count {
            let length = Int(entry.loadUnaligned(as: UInt32.self))
            var field = entry + MemoryLayout<UInt32>.size
            let returned = field.loadUnaligned(as: attribute_set_t.self)
            field += MemoryLayout<attribute_set_t>.size
            var failed = false
            if returned.commonattr & attrgroup_t(ATTR_CMN_ERROR) != 0 {
                failed = field.loadUnaligned(as: UInt32.self) != 0
                field += MemoryLayout<UInt32>.size
            }
            var name: Slice<UnsafeRawBufferPointer>?
            if returned.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 {
                // The offset of the name counts from the start of this reference
                let reference = field.loadUnaligned(as: attrreference_t.self)
                let bytes = UnsafeRawBufferPointer(
                    start: field + Int(reference.attr_dataoffset),
                    count: Int(reference.attr_length))
                name = bytes.prefix { $0 != 0 }
                field += MemoryLayout<attrreference_t>.size
            }
            var kind: ItemKind?
            if returned.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE) != 0 {
                kind =
                    switch field.loadUnaligned(as: fsobj_type_t.self) {
                        case fsobj_type_t(VREG.rawValue): .file
                        case fsobj_type_t(VDIR.rawValue): .folder
                        case fsobj_type_t(VLNK.rawValue), fsobj_type_t(VFIFO.rawValue),
                            fsobj_type_t(VSOCK.rawValue), fsobj_type_t(VCHR.rawValue),
                            fsobj_type_t(VBLK.rawValue):
                            .other
                        default: nil
                    }
                field += MemoryLayout<fsobj_type_t>.size
            }
            var size: Int64?
            if returned.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH) != 0 {
                size = Int64(field.loadUnaligned(as: off_t.self))
            }
            entry += length
            // If the attributes of an entry have an error, the caller must read them again
            if let name, !body(name, failed ? nil : kind, failed ? nil : size) {
                return true
            }
        }
    }
}
#endif

/// Returns `true` if two different paths belong to one item.
///
/// For example, `a` and `A` are one item on a volume that ignores the letter case.
func namesSameItem(_ path: String, _ other: String) -> Bool {
    guard path != other, let identity = itemIdentity(at: path) else {
        return false
    }
    return identity == itemIdentity(at: other)
}

// MARK: - Reading

/// Reads the attributes of an item. This does not follow symbolic links.
///
/// The values are the same as from `attributesOfItem` of `FileManager`. That method also reads many
/// other attributes, which takes more time than to compare two small files.
func fileAttributes(at path: String) -> Result<FileAttributes, FileSystemError> {
    var info = stat()
    guard lstat(path, &info) == 0 else {
        return .failure(posixFailure(.readAttributes, path: path))
    }
    return .success(FileAttributes(info))
}

/// Reads the whole content of a file.
func fileContents(at path: String, options: Data.ReadingOptions = []) -> Result<
    Data, FileSystemError
> {
    // `Data(contentsOf:)` gives the reason of an error, but `contents(atPath:)` of FileManager
    // returns only `nil`
    perform(.read, path: path) { _ in
        try Data(contentsOf: URL(filePath: path, directoryHint: .notDirectory), options: options)
    }
}

/// The number of bytes to read from each file at a time when two files are compared.
private let comparisonChunkSize = 256 * 1024

/// Compares the content of two files. This follows symbolic links.
///
/// This reads the files in small parts, so it needs little memory for files of any size. It stops
/// at the first difference.
///
/// - Returns: `true` if both files have the same bytes.
func fileContentsEqual(_ left: String, _ right: String) -> Result<Bool, FileSystemError> {
    let files = openForReading(left).flatMap { leftFile in
        openForReading(right).map { rightFile in (leftFile, rightFile) }
    }
    return files { leftFile, rightFile in contentsEqual(leftFile, rightFile) }
}

/// Compares the rest of two open files.
private func contentsEqual(_ left: OpenFile, _ right: OpenFile) -> Result<Bool, FileSystemError> {
    // For a small file, the buffer is one byte larger than the file, so one read reaches its end
    let chunkSize = left.size().map { min(comparisonChunkSize, $0 + 1) } ?? comparisonChunkSize
    return withHeapBuffer(byteCount: 2 * chunkSize) { buffer in
        let leftBuffer = UnsafeMutableRawBufferPointer(rebasing: buffer[..<chunkSize])
        let rightBuffer = UnsafeMutableRawBufferPointer(rebasing: buffer[chunkSize...])
        // A buffer on the heap always has an address, but `memcmp` on Linux does not accept `nil`
        guard let leftBytes = leftBuffer.baseAddress, let rightBytes = rightBuffer.baseAddress
        else {
            return .success(false)
        }
        while true {
            let counts = left.readChunk(into: leftBuffer).flatMap { leftCount in
                right.readChunk(into: rightBuffer).map { rightCount in (leftCount, rightCount) }
            }
            guard case .success(let (leftCount, rightCount)) = counts else {
                return counts.map { _ in false }
            }
            guard leftCount == rightCount,
                memcmp(leftBytes, rightBytes, leftCount) == 0
            else {
                return .success(false)
            }
            // If the buffer is not full, both files end here
            if leftCount < chunkSize {
                return .success(true)
            }
        }
    }
}

/// Runs a function with a temporary buffer on the heap.
///
/// `withUnsafeTemporaryAllocation` is not safe here, because it can use the stack for a large
/// buffer. The stack of a Swift concurrency thread has only 512 KB, and the process crashes if it
/// is full.
private func withHeapBuffer<Value>(
    byteCount: Int,
    _ body: (UnsafeMutableRawBufferPointer) -> Value
) -> Value {
    let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: byteCount, alignment: 16)
    defer { buffer.deallocate() }
    return body(buffer)
}

/// A file that is open to read it. Use `openForReading(_:)` to open one.
struct OpenFile {
    let descriptor: Int32
    let path: String

    /// Returns the size of the file, or `nil` if it cannot be read.
    func size() -> Int? {
        var info = stat()
        return fstat(descriptor, &info) == 0 ? Int(info.st_size) : nil
    }

    /// Reads bytes until the buffer is full or the file ends.
    ///
    /// - Parameter buffer: The buffer for the bytes.
    /// - Returns: The number of bytes. It is less than the size of the buffer only at the end of
    ///   the file.
    func readChunk(into buffer: UnsafeMutableRawBufferPointer) -> Result<Int, FileSystemError> {
        guard let start = buffer.baseAddress else {
            return .success(0)
        }
        var filled = 0
        while filled < buffer.count {
            let count = read(descriptor, start + filled, buffer.count - filled)
            if count > 0 {
                filled += count
            } else if count == 0 {
                break
            } else if errno != EINTR {
                return .failure(posixFailure(.read, path: path))
            }
        }
        return .success(filled)
    }

    /// Reads a number of bytes. The result has fewer bytes only at the end of the file.
    func readData(count: Int) -> Result<Data, FileSystemError> {
        var data = Data(count: count)
        let read = data.withUnsafeMutableBytes { readChunk(into: $0) }
        return read.map { count in data.prefix(count) }
    }

    /// Sets the offset at which the next read starts.
    func seek(to offset: Int) -> Result<Void, FileSystemError> {
        lseek(descriptor, off_t(offset), SEEK_SET) >= 0
            ? .success(()) : .failure(posixFailure(.read, path: path))
    }

    /// Waits until the bytes of the file are on the disk.
    ///
    /// On macOS, this uses a barrier: the disk stores these bytes before all later changes. This is
    /// much faster than `F_FULLFSYNC` and enough to replace a file safely. Some volumes, for
    /// example of a server, support neither the barrier nor `fsync`. This is not an error.
    func synchronize() -> Result<Void, FileSystemError> {
        #if canImport(Darwin)
        if fcntl(descriptor, F_BARRIERFSYNC) == 0 {
            return .success(())
        }
        #endif
        return fsync(descriptor) == 0 || [EINVAL, ENOTSUP, ENOTTY].contains(errno)
            ? .success(()) : .failure(posixFailure(.write, path: path))
    }
}

/// Waits until the bytes of a new file are on the disk.
///
/// Call this before the old copy of the file is deleted or replaced. If the power fails after that,
/// there is always one complete copy.
func storeOnDisk(_ path: String) -> Result<Void, FileSystemError> {
    let withFile = openForReading(path)
    return withFile { $0.synchronize() }
        .flatMapError { error in
            // The permissions of a copy can prevent that its owner reads it
            error.reason == .permissionDenied ? .success(()) : .failure(error)
        }
}

/// Opens a file to read it. This follows symbolic links.
func openFileDescriptor(forReadingAt path: String) -> Result<OpenFile, FileSystemError> {
    let descriptor = open(path, O_RDONLY | O_CLOEXEC)
    return descriptor >= 0
        ? .success(OpenFile(descriptor: descriptor, path: path))
        : .failure(posixFailure(.read, path: path))
}

/// Closes a file that was open to read it.
///
/// This always succeeds. No data can be lost, so an error does not matter.
func closeFileDescriptor(_ file: OpenFile) -> Result<Void, FileSystemError> {
    _ = close(file.descriptor)
    return .success(())
}

/// Creates an enumerator for the content of a directory and its subdirectories.
///
/// - Parameters:
///   - url: The directory.
///   - keys: The attributes to read for each item.
///   - options: The options of the enumerator.
///   - onError: A function that receives the error for each item that cannot be read. The
///     enumerator then continues with the next item.
func directoryEnumerator(
    at url: URL,
    includingPropertiesForKeys keys: [URLResourceKey],
    options: FileManager.DirectoryEnumerationOptions = [],
    onError: ((URL, any Error) -> Void)? = nil
) -> Result<FileManager.DirectoryEnumerator, FileSystemError> {
    guard
        let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: options,
            errorHandler: { url, error in
                onError?(url, error)
                return true
            })
    else {
        return .failure(
            FileSystemError(
                operation: .list, path: url.path(percentEncoded: false),
                reason: .other("it can't be enumerated")))
    }
    return .success(enumerator)
}

// MARK: - Writing

/// A file that is open to write to it.
///
/// Use `createForWriting(_:)` or `openForUpdating(_:)` to open one.
struct OutputFile {
    let descriptor: Int32
    let path: String

    /// Writes all bytes at the current offset.
    func writeChunk(_ bytes: UnsafeRawBufferPointer) -> Result<Void, FileSystemError> {
        guard let start = bytes.baseAddress else {
            return .success(())
        }
        var written = 0
        while written < bytes.count {
            let count = write(descriptor, start + written, bytes.count - written)
            if count > 0 {
                written += count
            } else if count == 0 || errno != EINTR {
                return .failure(posixFailure(.write, path: path))
            }
        }
        return .success(())
    }

    /// Writes all bytes at the current offset.
    func writeChunk(_ data: Data) -> Result<Void, FileSystemError> {
        data.withUnsafeBytes { writeChunk($0) }
    }
}

/// Creates a file and opens it to write to it.
///
/// This fails if an item already exists at the path. A symbolic link also counts.
func createFileDescriptor(forWritingAt path: String) -> Result<OutputFile, FileSystemError> {
    OngoingWork.shared.creating {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
        return descriptor >= 0
            ? .success(OutputFile(descriptor: descriptor, path: path))
            : .failure(posixFailure(.write, path: path))
    }
}

/// Opens an existing file to write to it. The content of the file stays.
func openFileDescriptor(forUpdatingAt path: String) -> Result<OutputFile, FileSystemError> {
    let descriptor = open(path, O_WRONLY | O_CLOEXEC)
    return descriptor >= 0
        ? .success(OutputFile(descriptor: descriptor, path: path))
        : .failure(posixFailure(.write, path: path))
}

/// Closes a file that was open to write to it.
///
/// Some volumes, such as network volumes, report the error of a write only at this point.
func closeFileDescriptor(_ file: OutputFile) -> Result<Void, FileSystemError> {
    close(file.descriptor) == 0 ? .success(()) : .failure(posixFailure(.write, path: file.path))
}

/// The number of bytes to read and write at a time when a file is copied.
let copyChunkSize = 1024 * 1024

/// Copies the rest of one open file to another.
///
/// This copies the file in small parts, so it needs little memory for a file of any size.
///
/// - Parameters:
///   - input: The file to read.
///   - output: The file to write.
///   - onChunk: A function that receives the number of copied bytes after each part.
/// - Returns: The number of copied bytes.
func copyContents(
    from input: OpenFile,
    to output: OutputFile,
    onChunk: (Int64) -> Void = { _ in }
) -> Result<Int64, FileSystemError> {
    withHeapBuffer(byteCount: copyChunkSize) { buffer in
        var copied: Int64 = 0
        while true {
            let chunk = input.readChunk(into: buffer).flatMap { count in
                output.writeChunk(UnsafeRawBufferPointer(rebasing: buffer[..<count])).map { count }
            }
            guard case .success(let count) = chunk else {
                return chunk.map { _ in copied }
            }
            copied += Int64(count)
            if count > 0 {
                onChunk(copied)
            }
            // If the buffer is not full, the file ends here
            if count < buffer.count {
                return .success(copied)
            }
        }
    }
}

/// Copies the bytes of a file to a new file.
///
/// The new file does not get the attributes of the source, such as its modification date.
///
/// - Parameters:
///   - source: The path of the file to read.
///   - destination: The path of the new file.
///   - onChunk: A function that receives the number of copied bytes after each part.
/// - Returns: The number of copied bytes.
func copyFileContents(
    from source: String,
    to destination: String,
    onChunk: (Int64) -> Void = { _ in }
) -> Result<Int64, FileSystemError> {
    let files = openForReading(source).flatMap { input in
        createForWriting(destination).map { output in (input, output) }
    }
    return files { input, output in copyContents(from: input, to: output, onChunk: onChunk) }
}

/// Writes bytes to a file, and creates it if it does not exist.
func writeFile(_ data: Data, to path: String, options: Data.WritingOptions = []) -> Result<
    Void, FileSystemError
> {
    perform(.write, path: path) { _ in
        try data.write(to: URL(fileURLWithPath: path), options: options)
    }
}

/// Creates a directory and all parent directories that do not exist.
///
/// This succeeds if the directory already exists. It uses POSIX calls, because their errors have a
/// clear reason on each platform. Foundation on Linux reports only an unknown error if a parent is
/// a file.
func createDirectory(at path: String) -> Result<Void, FileSystemError> {
    if mkdir(path, 0o777) == 0 {
        return .success(())
    }
    switch errno {
        case EEXIST:
            return existingDirectory(at: path)
        case ENOENT:
            let parent = path.parentPath
            guard !parent.isEmpty, parent != path else {
                return .failure(posixFailure(.createDirectory, path: path))
            }
            return createDirectory(at: parent).flatMap { _ in
                if mkdir(path, 0o777) == 0 {
                    return .success(())
                }
                // Another process can create the directory at the same time
                return errno == EEXIST
                    ? existingDirectory(at: path)
                    : .failure(posixFailure(.createDirectory, path: path))
            }
        default:
            return .failure(posixFailure(.createDirectory, path: path))
    }
}

/// Succeeds if the item that already exists at the path is a directory.
private func existingDirectory(at path: String) -> Result<Void, FileSystemError> {
    directoryExists(at: path)
        ? .success(())
        : .failure(FileSystemError(operation: .createDirectory, path: path, reason: .alreadyExists))
}

/// Copies a file with its attributes.
func copyItem(_ source: SourceFile, to destination: String) -> Result<Void, FileSystemError> {
    let copied = OngoingWork.shared.creating {
        perform(.copy, path: source.path, destination: destination) {
            try $0.copyItem(atPath: source.path, toPath: destination)
        }
    }
    #if canImport(Darwin)
    return copied
    #else
    // Foundation on Linux does not copy the modification date of a file
    return copied.flatMap { _ in copyAttributes(of: source, to: destination) }
    #endif
}

/// The switch for file clones.
///
/// A clone is a copy that uses the same blocks on the disk as its source. Tests turn clones off to
/// test the normal copy, which Linux and some volumes need.
enum Cloning {
    @TaskLocal static var isEnabled = true
}

/// Clones a file, if the volume can do this.
///
/// A clone uses the same blocks on the disk as its source, so it needs almost no time and space. It
/// keeps the same attributes as a copy. There is never an incomplete clone at the destination.
///
/// - Parameters:
///   - source: The path of the file.
///   - destination: The path of the clone.
/// - Returns: An error if an item already exists at the destination. A symbolic link also counts.
///   The result is `nil` if the clone is not possible for a different reason, for example on Linux
///   or between two volumes. In that case, copy the file.
func cloneItem(at source: String, to destination: String) -> Result<Void, FileSystemError>? {
    #if canImport(Darwin)
    guard Cloning.isEnabled else {
        return nil
    }
    // `copyfile` does not keep the access control list of a clone, but `clonefile` can
    return OngoingWork.shared.creating {
        if clonefile(source, destination, UInt32(CLONE_NOFOLLOW | CLONE_ACL)) == 0 {
            return .success(())
        }
        guard errno == EEXIST else {
            return nil
        }
        return .failure(
            FileSystemError(
                operation: .copy, path: source, destination: destination, reason: .alreadyExists))
    }
    #else
    return nil
    #endif
}

/// Moves an item. This fails if an item already exists at the destination.
func moveItem(at source: String, to destination: String) -> Result<Void, FileSystemError> {
    perform(.move, path: source, destination: destination) {
        try $0.moveItem(atPath: source, toPath: destination)
    }
}

/// Changes the name of an item. Use this to change only the letter case of a name.
///
/// This replaces an item that already has the new name.
func renameItem(at source: String, to destination: String) -> Result<Void, FileSystemError> {
    rename(source, destination) == 0 ? .success(()) : .failure(posixFailure(.move, path: source))
}

/// Moves a file, and replaces a file that already exists at the destination.
///
/// The change occurs in one step, so there is always a complete file at the destination, also after
/// a power failure. The new file keeps its own attributes.
func moveReplacingItem(at source: String, to destination: String) -> Result<
    Void, FileSystemError
> {
    guard fileExists(at: destination) else {
        return moveItem(at: source, to: destination)
    }
    return storeOnDisk(source).flatMap { _ in
        perform(.move, path: source, destination: destination) {
            _ = try $0.replaceItemAt(
                URL(fileURLWithPath: destination),
                withItemAt: URL(fileURLWithPath: source),
                backupItemName: nil,
                options: [.usingNewMetadataOnly]
            )
        }
    }
}

/// Deletes an item. A directory is deleted with its content.
func removeItem(at path: String) -> Result<Void, FileSystemError> {
    perform(.remove, path: path) { try $0.removeItem(atPath: path) }
}

/// Deletes an item. This also succeeds if there is no item at the path.
func removeItemIfPresent(at path: String) -> Result<Void, FileSystemError> {
    removeItem(at: path).flatMapError { error in
        error.reason == .notFound ? .success(()) : .failure(error)
    }
}
