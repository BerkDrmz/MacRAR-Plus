import Foundation
import Darwin

/// Short lived, only for one Finder extraction. Arm every descriptor before
/// listing. Never clear events, so an edit followed by a restore also fails.
final class VolumeWatch {
    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modified, modifiedNS, changed, changedNS: Int

        init(_ s: stat) {
            device = s.st_dev
            inode = s.st_ino
            size = s.st_size
            modified = s.st_mtimespec.tv_sec
            modifiedNS = s.st_mtimespec.tv_nsec
            changed = s.st_ctimespec.tv_sec
            changedNS = s.st_ctimespec.tv_nsec
        }
    }

    private final class Scan {
        let worker = DispatchQueue(label: "MacRARPlus.volume-verification", qos: .userInitiated)
        let group = DispatchGroup()
        let stop = TaskCancellation()
        var result: Result<ArchiveRevision, Error>?
        var comparison: Result<Bool, Error>?
    }
    private let scan = Scan()
    private let queue = kqueue()
    private var handles = [Int32]()
    private var stamps = [Stamp]()
    private let source: URL
    let files: [URL]
    private static var changed: ArchiveSafetyError {
        ArchiveSafetyError(message: P("Arşiv değişti. Listeyi yeniden yükleyin.", "Archive changed. Reload the listing."))
    }

    static func start(_ url: URL, cancellation: TaskCancellation) -> VolumeWatch? {
        guard url.pathExtension.lowercased() == "rar",
              let first = try? fileStatusWithoutFollowingLinks(url), first.st_size >= 64 << 20,
              EnergyPolicy.verificationWorkers > 1,
              let files = try? ArchiveRevision.volumeURLs(url), (2...32).contains(files.count),
              files.allSatisfy({ $0.pathExtension.lowercased() == "rar" }) else { return nil }
        return try? VolumeWatch(url, files: files, cancellation: cancellation)
    }

    init(_ url: URL, files: [URL], cancellation: TaskCancellation) throws {
        source = url
        self.files = files
        guard queue >= 0, fcntl(queue, F_SETFD, FD_CLOEXEC) == 0 else { throw Self.changed }
        let local = try fileStatusWithoutFollowingLinks(URL(fileURLWithPath: "/private/var"))
        for file in files {
            try cancellation.check()
            try ArchiveSafety.rejectLinks(in: file)
            let before = try fileStatusWithoutFollowingLinks(file)
            guard before.st_dev == local.st_dev, before.st_mode & S_IFMT == S_IFREG else { throw Self.changed }
            let fd = open(file.path, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw Self.changed }
            handles.append(fd)
            var event = kevent64_s(ident: UInt64(fd), filter: Int16(EVFILT_VNODE), flags: UInt16(EV_ADD),
                                   fflags: UInt32(NOTE_DELETE | NOTE_WRITE | NOTE_EXTEND | NOTE_ATTRIB | NOTE_LINK | NOTE_RENAME | NOTE_REVOKE),
                                   data: 0, udata: 0, ext: (0, 0))
            var status = stat()
            guard kevent64(queue, &event, 1, nil, 0, 0, nil) == 0, fstat(fd, &status) == 0,
                  Stamp(status) == Stamp(before) else { throw Self.changed }
            stamps.append(Stamp(status))
        }
        try check()
        // Capture only the scan, so abandoning a password prompt cancels I/O.
        scan.worker.async(group: scan.group) { [scan] in
            scan.result = Result {
                try ArchiveRevision.read(url) { scan.stop.cancelled || cancellation.cancelled }
            }
        }
    }

    deinit {
        scan.stop.cancel()
        if queue >= 0 { close(queue) }
        for fd in handles { close(fd) }
    }

    func check() throws {
        guard try ArchiveRevision.volumeURLs(source) == files else { throw Self.changed }
        for (file, stamp) in Swift.zip(files, stamps) {
            try ArchiveSafety.rejectLinks(in: file)
            guard try Stamp(fileStatusWithoutFollowingLinks(file)) == stamp else { throw Self.changed }
        }
        var event = kevent64_s()
        var timeout = timespec()
        guard kevent64(queue, nil, 0, &event, 1, 0, &timeout) == 0 else { throw Self.changed }
    }

    /// Queue the second complete read behind the first, never concurrently
    /// with it. The kernel watch spans both reads and the entire extraction.
    func compareDuringExtraction() {
        scan.worker.async(group: scan.group) { [scan, source] in
            scan.comparison = Result {
                guard let first = scan.result else { throw Self.changed }
                return try first.get() == ArchiveRevision.read(source) { scan.stop.cancelled }
            }
        }
    }

    func verify(_ token: TaskCancellation) throws {
        try check()
        token.onCancel { [scan] in scan.stop.cancel() }
        defer { token.clearHandler() }
        scan.group.wait()
        try token.check()
        guard let result = scan.comparison, try result.get() else { throw Self.changed }
        try check()
    }
}
