import Darwin
import Foundation

/// Write into a private directory. A reader sees either the old file or the complete new one.
enum SummaryFile {
    static func write(_ item: Snapshot, home: URL) throws {
        let data = try item.encode()
        guard data.count <= Snapshot.maxSize else { throw CocoaError(.fileWriteUnknown) }
        let folder = home.appendingPathComponent(Snapshot.directory, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let directory = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { Darwin.close(directory) }
        var info = stat()
        guard fstat(directory, &info) == 0, info.st_uid == getuid(),
            info.st_mode & 0o777 == 0o700 || fchmod(directory, 0o700) == 0
        else { throw CocoaError(.fileWriteNoPermission) }

        let name = UUID().uuidString
        let fd = openat(directory, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { unlinkat(directory, name, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
        guard renameat(directory, name, directory, Snapshot.filename) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
