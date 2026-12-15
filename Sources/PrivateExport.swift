import Foundation
import Darwin

enum PrivateExport {
    /// A user-selected, new regular file. Never replace or follow an existing
    /// destination. Keep the descriptor open until all bytes are synchronized.
    /// A failed write removes the file this call created, so a full disk
    /// cannot leave a truncated export that blocks retrying the same name.
    static func write(_ data: Data, to url: URL) throws {
        guard url.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var created = stat()
        let identified = fstat(fd, &created) == 0
        // Remove only the inode this call created, never a replacement.
        func discard() {
            var current = stat()
            if identified, lstat(url.path, &current) == 0,
               current.st_dev == created.st_dev, current.st_ino == created.st_ino { unlink(url.path) }
        }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        do {
            try file.write(contentsOf: data)
            try file.synchronize()
        } catch {
            discard(); close(fd)
            throw error
        }
        guard close(fd) == 0 else {
            let failure = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            discard()
            throw failure
        }
    }
}
