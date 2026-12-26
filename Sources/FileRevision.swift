import Foundation
import CryptoKit
import Darwin

/// Read only the directory entry. Foundation's full attributes dictionary also
/// fetches extended attributes, which can stall on a file provider or a parent.
func fileStatusWithoutFollowingLinks(_ url: URL) throws -> stat {
    try url.withUnsafeFileSystemRepresentation { path in
        guard let path else { throw CocoaError(.fileReadInvalidFileName) }
        var status = stat()
        while Darwin.lstat(path, &status) != 0 {
            let code = errno
            if code == EINTR { continue }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        return status
    }
}

/// Cheap snapshots for detecting changes without watchers or background polling.
struct FileRevision: Equatable {
    let size: UInt64
    let modified: Date
    let inode: UInt64
    static func read(_ url: URL) throws -> FileRevision {
        let status = try fileStatusWithoutFollowingLinks(url)
        let time = status.st_mtimespec
        let modified = Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
        return FileRevision(size: UInt64(clamping: status.st_size), modified: modified, inode: status.st_ino)
    }
}

/// Strong checks run only at operation boundaries.
struct ContentRevision: Equatable {
    let metadata: FileRevision
    let digest: Data

    static func read(_ url: URL, cancelled: () -> Bool = { false }) throws -> ContentRevision {
        try ArchiveSafety.rejectLinks(in: url)
        let before = try FileRevision.read(url)
        let digest = try contentDigest(url, cancelled: cancelled)
        guard try FileRevision.read(url) == before else {
            throw ArchiveSafetyError(message: P("Dosya okuma sırasında değişti. Yeniden deneyin.", "File changed while reading. Try again."))
        }
        return ContentRevision(metadata: before, digest: digest)
    }

    static func contentDigest(_ url: URL, cancelled: () -> Bool) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        let size = 1024 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 64)
        defer { buffer.deallocate() }
        while true {
            if cancelled() { throw CocoaError(.userCancelled) }
            let n = Darwin.read(handle.fileDescriptor, buffer, size)
            if n < 0 && errno == EINTR { continue }
            guard n >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            if n == 0 { break }
            hash.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: n))
        }
        return Data(hash.finalize())
    }
}

/// Receipts for rollback only. Include descendants so an edit inside a moved folder
/// cannot be mistaken for an untouched output. No watchers or idle hashing are used.
struct TransferRevision: Equatable {
    struct Node: Equatable {
        let inode: UInt64
        let device: UInt64
        let content: ContentRevision?
    }
    let nodes: [String: Node]

    static func read(_ root: URL, cancelled: () -> Bool = { false }) throws -> TransferRevision {
        let fm = FileManager.default
        try ArchiveSafety.rejectLinks(in: root)
        var nodes = [String: Node]()
        func append(_ url: URL, name: String) throws -> Bool {
            if cancelled() { throw CocoaError(.userCancelled) }
            let attrs = try fm.attributesOfItem(atPath: url.path)
            let type = attrs[.type] as? FileAttributeType
            guard type == .typeDirectory || type == .typeRegular else {
                throw ArchiveSafetyError(message: P("Aktarılan dosya değişti; korundu: ", "Transferred item changed; it was preserved: ") + url.path)
            }
            nodes[name] = Node(inode: (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0,
                               device: (attrs[.systemNumber] as? NSNumber)?.uint64Value ?? 0,
                               content: type == .typeRegular ? try ContentRevision.read(url, cancelled: cancelled) : nil)
            return type == .typeDirectory
        }
        if try append(root, name: "") {
            var failure: Error?
            guard let iterator = fm.enumerator(at: root, includingPropertiesForKeys: nil, errorHandler: { _, error in failure = error; return false }) else { throw CocoaError(.fileReadUnknown) }
            for case let child as URL in iterator {
                _ = try append(child, name: String(child.path.dropFirst(root.path.count + 1)))
            }
            if let failure { throw failure }
        }
        return TransferRevision(nodes: nodes)
    }

    /// Detach without replacing anything, then recheck inside the private folder.
    /// A concurrent replacement must stay at its public path or in recovery.
    func reclaim(_ target: URL, to held: URL) throws {
        let fm = FileManager.default
        guard try Self.read(target) == self else {
            throw ArchiveSafetyError(message: P("Hedef başka bir uygulama tarafından değiştirildi; korundu: ", "Another application changed the destination; it was preserved: ") + target.path)
        }
        try ArchiveSafety.rejectLinks(in: held)
        try fm.moveItem(at: target, to: held)
        do {
            guard try Self.read(held) == self else { throw CocoaError(.fileReadUnknown) }
        } catch {
            // moveItem refuses to overwrite a newer public item. If restoring fails,
            // the caller retains the private recovery folder, including this item.
            try? fm.moveItem(at: held, to: target)
            throw error
        }
    }
}

/// Include every part: changing a later volume must invalidate an old listing too.
struct ArchiveRevision: Equatable {
    struct Part: Equatable { let name: String; let content: ContentRevision }
    let parts: [Part]

    // Only overlap large reads on the startup data volume. Keep network,
    // external and small inputs on the ordinary sequential path.
    private static func workerCount(for files: [URL]) -> Int {
        guard files.count > 1, let first = try? fileStatusWithoutFollowingLinks(files[0]),
              first.st_size >= 32 * 1024 * 1024,
              let local = try? fileStatusWithoutFollowingLinks(URL(fileURLWithPath: "/private/var")),
              first.st_dev == local.st_dev else { return 1 }
        return min(files.count, EnergyPolicy.verificationWorkers)
    }

    static func readParts(_ files: [URL], workers: Int, cancelled: () -> Bool) throws -> [Part] {
        guard workers > 1, files.count > 1 else {
            return try files.map { Part(name: $0.lastPathComponent, content: try ContentRevision.read($0, cancelled: cancelled)) }
        }
        let lock = NSLock()
        var results = [Part?](repeating: nil, count: files.count)
        var failure: Error?
        let count = min(workers, files.count)
        DispatchQueue.concurrentPerform(iterations: count) { worker in
            for i in stride(from: worker, to: files.count, by: count) {
                do {
                    let content = try ContentRevision.read(files[i]) {
                        lock.withLock { failure != nil || cancelled() }
                    }
                    lock.withLock { results[i] = Part(name: files[i].lastPathComponent, content: content) }
                } catch {
                    lock.withLock { if failure == nil { failure = error } }
                    return
                }
            }
        }
        if let failure { throw failure }
        return try results.map {
            guard let part = $0 else { throw CocoaError(.fileReadUnknown) }
            return part
        }
    }

    static func volumeURLs(_ url: URL) throws -> [URL]? {
        let parent = url.deletingLastPathComponent(), name = url.lastPathComponent
        var pattern: String?
        if let range = name.range(of: #"\.part\d+\.(rar|sfx)$"#, options: [.regularExpression, .caseInsensitive]) {
            pattern = "^" + NSRegularExpression.escapedPattern(for: String(name[..<range.lowerBound])) + #"\.part\d+\.(rar|sfx)$"#
        } else if let range = name.range(of: #"\.\d{3,}$"#, options: .regularExpression) {
            pattern = "^" + NSRegularExpression.escapedPattern(for: String(name[..<range.lowerBound])) + #"\.\d{3,}$"#
        } else if url.pathExtension.lowercased() == "zip" {
            let base = url.deletingPathExtension()
            if ["z01", "Z01"].contains(where: { FileManager.default.fileExists(atPath: base.appendingPathExtension($0).path) }) {
                pattern = "^" + NSRegularExpression.escapedPattern(for: base.lastPathComponent) + #"\.(?:zip|z\d{2,})$"#
            }
        } else if ["rar", "sfx"].contains(url.pathExtension.lowercased()) || url.pathExtension.range(of: #"^r\d\d$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            let stem = NSRegularExpression.escapedPattern(for: url.deletingPathExtension().lastPathComponent)
            let legacy = "^" + stem + #"\.r\d\d$"#
            if try FileManager.default.contentsOfDirectory(atPath: parent.path).contains(where: { $0.range(of: legacy, options: [.regularExpression, .caseInsensitive]) != nil }) {
                pattern = "^" + stem + #"\.(?:rar|sfx|r\d\d)$"#
            }
        }
        guard let pattern else { return nil }
        let matcher = try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        let files = try FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)
            .filter {
                let file = $0.lastPathComponent
                return matcher.firstMatch(in: file, range: NSRange(file.startIndex..., in: file)) != nil
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard files.contains(where: { $0.lastPathComponent == name }) else { throw CocoaError(.fileReadNoSuchFile) }
        return files
    }

    static func read(_ url: URL, cancelled: () -> Bool = { false }) throws -> ArchiveRevision {
        guard let files = try volumeURLs(url) else {
            return ArchiveRevision(parts: [Part(name: "", content: try ContentRevision.read(url, cancelled: cancelled))])
        }
        let parts = try readParts(files, workers: workerCount(for: files), cancelled: cancelled)
        guard try volumeURLs(url) == files else { throw ArchiveSafetyError(message: P("Arşiv parçaları okuma sırasında değişti.", "Archive volumes changed while reading.")) }
        return ArchiveRevision(parts: parts)
    }
}
