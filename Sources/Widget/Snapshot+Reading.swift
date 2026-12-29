import Darwin
import Foundation

extension Snapshot {
    // The extension has read access to exactly this file in the user's home directory.
    static func read(now: Date) -> Snapshot? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        let url = URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent(directory).appendingPathComponent(filename)
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            info.st_uid == getuid(), info.st_size <= maxSize
        else { return nil }
        return decode(try? file.read(upToCount: maxSize + 1), now: now)
    }

    static func combined(_ local: Snapshot?, _ publicFeed: Forecast?, now: Date) -> Snapshot? {
        guard let publicFeed else { return local }
        if let local, let last = local.last,
            last > publicFeed.lastReset
                || (last == publicFeed.lastReset && (local.updated ?? .distantPast) >= publicFeed.updated)
        {
            return local
        }
        let sameReset = local?.last == publicFeed.lastReset
        var times = sameReset ? local?.pending(at: now) ?? [] : []
        let deadline = publicFeed.activeDeadline(at: now)
        if let deadline {
            times.append(Slot(time: deadline, deadline: true))
        }
        return Snapshot(
            generated: local?.generated ?? now, last: publicFeed.lastReset,
            times: times, account: local?.account ?? [], updated: publicFeed.updated,
            hidesQuota: local?.hidesQuota,
            untimedUntil: sameReset && deadline == nil ? local?.untimedUntil : nil)
    }
}
