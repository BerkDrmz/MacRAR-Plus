import Foundation
import Darwin
import zlib

extension ArchiveEntry {
    private var unixMode: Substring? { attributes.split(separator: " ").last }
    var isArchiveLink: Bool {
        linkTarget != nil || attributes.hasPrefix("l") || attributes.contains(" l") || attributes.contains("lrwx")
    }
    var isZIPLinkPlaceholder: Bool {
        !isDirectory && !encrypted && linkTarget == nil && unixMode?.first == "l" &&
            size > 0 && size < Int64(PATH_MAX) && name.utf8.count < Int(PATH_MAX) &&
            name == ArchiveSafety.relativePath(name) && UInt32(crc, radix: 16) != nil
    }
}

extension ArchiveInfo {
    func selectionContainsZIPLinks(_ names: [String]?) -> Bool {
        guard !zipLinkNames.isEmpty else { return false }
        guard let names else { return true }
        let selected = Set(names)
        return zipLinkNames.contains { ArchiveSafety.isSelected($0, in: selected) }
    }

    /// A file panel returns a directory, while Extract to Folder already
    /// supplies an archive-named path. Never merge restored links into either.
    func extractionDestination(_ dest: String, isParent: Bool, names: [String]?) -> String {
        guard selectionContainsZIPLinks(names) else { return dest }
        let folder = isParent ? (dest as NSString).appendingPathComponent(ArchiveNames.folderName(for: path)) : dest
        return uniquePath(folder)
    }
}

/// A ZIP Unix symlink stores the relative target in its file data. Read only
/// that data on stdout. Never ask the archive engine to materialize a link.
struct ZIPFileLink {
    private let name: String
    private let target: String
    private let resolved: String

    private static func invalid(_ name: String) -> ArchiveSafetyError {
        ArchiveSafetyError(message: P("Bağlantı, seçilen dosyalardan birine güvenle yönlendirilemiyor: ",
                                      "Link does not safely point to a selected file: ") + name)
    }

    /// Called after validating the entire listing, including path collisions.
    static func prepare(_ entries: [ArchiveEntry], archive: String, destination: String,
                        token: TaskCancellation) throws -> [ZIPFileLink] {
        let links = entries.filter(\.isArchiveLink)
        guard !links.isEmpty else { return [] }
        guard !FileManager.default.fileExists(atPath: destination) else {
            throw ArchiveSafetyError(message: P("Bağlantıları korumak için henüz var olmayan yeni bir klasöre çıkartın. Mevcut dosyalar korunuyor.",
                                                "Extract to a new folder that does not yet exist to preserve links. Existing files were kept."))
        }
        let files = Set(entries.lazy.filter { !$0.isDirectory && !$0.isArchiveLink }.map(\.name))
        var result = [ZIPFileLink]()
        // Bound both process arguments and output, even with a large listing.
        for start in stride(from: 0, to: links.count, by: 32) {
            let batch = links[start..<min(start + 32, links.count)]
            guard batch.allSatisfy(\.isZIPLinkPlaceholder) else { throw invalid(links[start].name) }
            let args = ["x", "-tzip", "-so", "-spd", "-ssc"] + batch.map { "-i!" + $0.name } + ["--", archive]
            let process = RarRunner.makeProcess(.sevenZip, args, cwd: nil)
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try token.check()
            try process.run()
            token.onCancel { if process.isRunning { process.terminate() } }
            defer { token.clearHandler() }
            let size = batch.reduce(0) { $0 + Int($1.size) }
            let bytes = output.fileHandleForReading.readData(ofLength: size + 1)
            try? output.fileHandleForReading.close()
            if bytes.count > size && process.isRunning { process.terminate() }
            process.waitUntilExit()
            try token.check()
            guard process.terminationStatus == 0, bytes.count == size else { throw invalid(links[start].name) }
            // A concatenated stream is usable only if every entry matches its
            // listed size and CRC in order. Never infer boundaries from text.
            var offset = 0
            for entry in batch {
                let end = offset + Int(entry.size)
                let data = bytes[offset..<end]
                let crc = data.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count)) }
                guard UInt32(crc) == UInt32(entry.crc, radix: 16),
                      let text = String(data: data, encoding: .utf8),
                      let path = resolve(text, from: entry.name), files.contains(path) else { throw invalid(entry.name) }
                result.append(ZIPFileLink(name: entry.name, target: text, resolved: path))
                offset = end
            }
        }
        return result
    }

    /// Permit leading ../ only while still inside staging. No directory
    /// traversal after entering a child, so a link cannot act as a parent.
    private static func resolve(_ text: String, from name: String) -> String? {
        guard !text.isEmpty, !text.hasPrefix("~"), !text.utf8.contains(where: {
            $0 < 32 || $0 == 127 || $0 == 92 || $0 == 58
        }) else { return nil }
        var parts = name.utf8.split(separator: 47, omittingEmptySubsequences: false).dropLast().map { String(decoding: $0, as: UTF8.self) }
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        var descended = false
        for raw in text.utf8.split(separator: 47, omittingEmptySubsequences: false) {
            let part = String(decoding: raw, as: UTF8.self)
            switch part {
            case "": return nil
            case ".": guard !descended else { return nil }
            case "..":
                guard !descended, !parts.isEmpty else { return nil }
                parts.removeLast()
            default: descended = true; parts.append(part)
            }
        }
        return descended ? parts.joined(separator: "/") : nil
    }

    /// Only after ordinary files passed validateExtracted, immediately before
    /// the private tree is renamed as a whole. Never merge through these links.
    func restore(in staging: URL) throws {
        let file = staging.appendingPathComponent(resolved)
        let link = staging.appendingPathComponent(name)
        try ArchiveSafety.rejectLinks(in: file)
        try ArchiveSafety.rejectLinks(in: link.deletingLastPathComponent())
        let status = try fileStatusWithoutFollowingLinks(file)
        guard status.st_mode & S_IFMT == S_IFREG, status.st_nlink == 1 else { throw Self.invalid(name) }
        // Preserve the ZIP's exact UTF-8 target, even on a normalizing volume.
        try link.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw Self.invalid(name) }
            guard target.withCString({ Darwin.symlink($0, path) }) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }
}
