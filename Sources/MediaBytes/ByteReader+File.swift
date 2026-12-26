import FPBracket
import Foundation

extension ByteReader {
    /// A file that is open while the body of the bracket runs. Symbolic links are followed.
    package static func file(
        at path: String, limit: Int = defaultLimit
    ) -> Bracket<ByteReader, MediaTagsError> {
        Bracket(
            acquire: { openFile(at: path) },
            // Nothing was written, so a failure to close loses nothing
            dispose: { descriptor in
                _ = close(descriptor)
                return .success(())
            }
        )
        .flatMap { descriptor in
            .fromAcquire { reader(of: descriptor, limit: limit) }
        }
    }

    private static func openFile(at path: String) -> Result<Int32, MediaTagsError> {
        // Without O_NONBLOCK, opening a named pipe waits for someone to write to it
        let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        return descriptor >= 0 ? .success(descriptor) : .failure(unreadable(errno))
    }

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
            ByteReader(size: Int(info.st_size), limit: limit) { buffer, offset in
                read(from: descriptor, at: offset, into: buffer)
            })
    }

    /// Fills the buffer from an offset of an open file, less only where the file ends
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
