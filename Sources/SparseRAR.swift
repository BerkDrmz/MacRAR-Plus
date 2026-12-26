import Foundation
import Darwin

/// Use UnRAR for decoding and integrity checks. Only change how the decoded
/// bytes of a plain Unix file reach the local filesystem.
struct SparseRAR {
    let entry: ArchiveEntry
    let modified: timespec

    /// Start with normal extraction. Peek at the file UnRAR is already
    /// writing, on its output reader queue. Samples only select a strategy,
    /// never determine which bytes to skip. The stream still checks every byte.
    final class Probe {
        private let target: URL
        private var attempts = 0
        private var finished = false
        private(set) var triggered = false

        init(_ candidate: SparseRAR, staging: URL) {
            target = staging.appendingPathComponent(candidate.entry.name)
        }

        func shouldSwitch() -> Bool {
            guard !finished, attempts < 64 else { return false }
            attempts += 1
            guard let status = try? fileStatusWithoutFollowingLinks(target),
                  status.st_mode & S_IFMT == S_IFREG, status.st_size >= 16 << 20 else { return false }
            finished = true
            guard let local = try? fileStatusWithoutFollowingLinks(URL(fileURLWithPath: "/private/var")),
                  status.st_dev == local.st_dev, (try? ArchiveSafety.rejectLinks(in: target)) != nil else { return false }
            let fd = open(target.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            var current = stat()
            guard fstat(fd, &current) == 0, current.st_ino == status.st_ino,
                  current.st_dev == status.st_dev, current.st_mode & S_IFMT == S_IFREG else { return false }
            var block = [UInt8](repeating: 0, count: 4096)
            var empty = 0
            for index in 0..<16 {
                guard pread(fd, &block, 4096, off_t(index) << 20) == 4096 else { return false }
                if block.allSatisfy({ $0 == 0 }) { empty += 1 }
            }
            triggered = empty >= 4
            return triggered
        }
    }

    init?(_ info: ArchiveInfo) {
        guard info.kind == .rar, !info.isSolid, info.details.hasPrefix("RAR 5"),
              let file = info.entries.first(where: { !$0.isDirectory && $0.size >= 128 << 20 }),
              file.attributes == "-rw-r--r--", file.linkTarget == nil,
              file.compression.contains(" -m0 "), !file.crc.isEmpty,
              file.name.range(of: #"^[A-Za-z0-9_][A-Za-z0-9_./ -]*$"#, options: .regularExpression) != nil,
              ArchiveSafety.relativePath(file.name) == file.name, !file.name.split(separator: "/").contains(".."),
              info.entries.allSatisfy({ $0.name == file.name || !$0.name.lowercased().hasSuffix("/" + file.name.lowercased()) }),
              let raw = file.preciseTime else { return nil }
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1].count == 9, let nanos = Int(parts[1]), (0..<1_000_000_000).contains(nanos) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = formatter.date(from: String(parts[0])), formatter.string(from: date) == parts[0],
              formatter.string(from: date.addingTimeInterval(3600)) != parts[0],
              formatter.string(from: date.addingTimeInterval(-3600)) != parts[0] else { return nil }
        entry = file
        modified = timespec(tv_sec: Int(date.timeIntervalSince1970), tv_nsec: nanos)
    }

    /// A failed probe, unsupported metadata or dense data falls back to normal
    /// extraction. No partial stream is ever published.
    func extract(_ archive: String, into staging: URL, password: String?, token: TaskCancellation,
                 progress: (Double) -> Void) throws -> Bool {
        let destination = staging.appendingPathComponent(entry.name)
        let parent = destination.deletingLastPathComponent()
        let local = try fileStatusWithoutFollowingLinks(URL(fileURLWithPath: "/private/var"))
        guard try fileStatusWithoutFollowingLinks(staging).st_dev == local.st_dev else { return false }
        try token.check()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try ArchiveSafety.rejectLinks(in: destination)
        let fd = open(destination.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return false }
        var keep = false, closed = false
        defer {
            if !closed { close(fd) }
            if !keep { try? FileManager.default.removeItem(at: destination) }
        }
        let args = ["p", "-idq", "-ierr"] + RarRunner.passwordArgs(password) + ["--", archive, entry.name]
        let process = RarRunner.makeProcess(.unrar, args, cwd: nil)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        token.onCancel { if process.isRunning { process.terminate() } }
        defer { token.clearHandler() }
        let complete = copyStream(pipe.fileHandleForReading.fileDescriptor, fd, token, progress)
        try? pipe.fileHandleForReading.close()
        if !complete, process.isRunning { process.terminate() }
        process.waitUntilExit()
        try token.check()
        guard complete, process.terminationReason == .exit, process.terminationStatus == 0 else { return false }
        var times = [modified, modified]
        guard futimens(fd, &times) == 0 else { return false }
        closed = true
        keep = close(fd) == 0
        return keep
    }

    private func copyStream(_ input: Int32, _ output: Int32, _ token: TaskCancellation,
                            _ progress: (Double) -> Void) -> Bool {
        let capacity = 256 * 1024
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 64)
        let zeros = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 64)
        defer { bytes.deallocate(); zeros.deallocate() }
        memset(zeros, 0, capacity)
        var offset: Int64 = 0, skipped: Int64 = 0
        var last = 0.0
        while !token.cancelled {
            let n = Darwin.read(input, bytes, capacity)
            if n < 0 && errno == EINTR { continue }
            guard n >= 0, n <= entry.size - offset else { return false }
            if n == 0 { return offset == entry.size && ftruncate(output, offset) == 0 }
            if memcmp(bytes, zeros, n) == 0 {
                skipped += Int64(n)
            } else {
                var written = 0
                while written < n {
                    let count = pwrite(output, bytes.advanced(by: written), n - written, offset + Int64(written))
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else { return false }
                    written += count
                }
            }
            offset += Int64(n)
            // Bound the cost of probing ordinary media and disk images.
            if offset >= 16 << 20 && skipped < 4 << 20 { return false }
            let fraction = Double(offset) / Double(entry.size)
            if fraction >= last + 0.01 { progress(fraction); last = fraction }
        }
        return false
    }
}
