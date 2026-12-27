import FPBracket
import Foundation

extension ByteReader {
    /// The number of bytes that one system call reads ahead.
    ///
    /// Most formats keep several headers in a part of this size.
    private static let windowSize = 4_096

    /// Opens a file for as long as the body of the bracket runs.
    ///
    /// The bracket closes the file when the body returns, also after a failure. Symbolic links
    /// are followed. A folder, a named pipe or a device fails with
    /// ``MediaTagsError/unreadable(_:)``.
    ///
    /// - Parameters:
    ///   - path: The path of the file.
    ///   - limit: The total cost of the reads that the reader permits, in bytes.
    /// - Returns: A bracket that gives a reader of the open file to its body.
    @usableFromInline
    package static func file(
        at path: String, limit: Int = defaultLimit
    ) -> Bracket<ByteReader, MediaTagsError> {
        Bracket(
            acquire: { openFile(at: path) },
            // Nothing was written, so a failure to close the file loses no data
            dispose: { descriptor in
                _ = close(descriptor)
                return .success(())
            }
        )
        .flatMap { descriptor in
            .fromAcquire { reader(of: descriptor, limit: limit) }
        }
    }

    /// Opens a file for reading and returns its descriptor.
    private static func openFile(at path: String) -> Result<Int32, MediaTagsError> {
        // Without O_NONBLOCK, opening a named pipe waits until a program writes to it
        let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        return descriptor >= 0 ? .success(descriptor) : .failure(unreadable(errno))
    }

    /// Makes a reader for an open descriptor. Fails if the descriptor is not a regular file.
    private static func reader(
        of descriptor: Int32, limit: Int
    ) -> Result<ByteReader, MediaTagsError> {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            return .failure(unreadable(errno))
        }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            return .failure(.unreadable("it is not a file"))
        }
        return .success(
            ByteReader(
                size: Int(info.st_size), limit: limit, windowSize: windowSize
            ) { buffer, offset in
                read(from: descriptor, at: offset, into: buffer)
            })
    }

    /// Fills a buffer with the bytes of an open file, starting at an offset.
    ///
    /// - Returns: The number of bytes read. It is less than the size of the buffer only if the
    ///   file ends first.
    private static func read(
        from descriptor: Int32, at offset: Int, into buffer: UnsafeMutableRawBufferPointer
    ) -> Result<Int, MediaTagsError> {
        guard let start = buffer.baseAddress else {
            return .success(0)
        }
        var filled = 0
        while filled < buffer.count {
            let count = pread(
                descriptor, start + filled, buffer.count - filled, off_t(offset + filled))
            if count > 0 {
                filled += count
            } else if count == 0 {
                break
            } else if errno != EINTR {
                return .failure(unreadable(errno))
            }
        }
        return .success(filled)
    }

    /// Describes a system error code in words.
    private static func unreadable(_ code: Int32) -> MediaTagsError {
        switch code {
            case ENOENT: .unreadable("no such file or directory")
            case EACCES, EPERM: .unreadable("permission denied")
            default:
                .unreadable(
                    POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO).localizedDescription)
        }
    }
}
