import Foundation

// Shared by the app and Finder. Menu creation never enumerates a selected folder.
enum ArchiveNames {
    /// Uygulamanın açabildiği uzantılar
    static let openable: Set<String> = [
        "rar", "zip", "7z", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "zst", "tzst", "lz4", "lzma", "tlz", "z",
        "cab", "arj", "lzh", "lha", "cpio", "iso", "wim", "swm", "esd", "deb", "rpm", "jar", "war", "ear", "apk", "ipa",
        "xpi", "crx", "nupkg", "msi", "chm", "udf", "vhd", "vhdx", "vmdk", "qcow2", "squashfs", "cramfs", "ext", "ext2", "ext3", "ext4",
        "hfs", "hfsx", "dmg", "xar", "pkg", "ar", "a", "lib", "zipx", "br", "001", "lz", "uue", "bzip2", "gzip", "sfx",
    ]

    static func isArchive(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        if openable.contains(ext) || ext.range(of: #"^\d{3,}$"#, options: .regularExpression) != nil { return true }
        return ext.range(of: #"^(?:r\d\d|z\d{2,})$"#, options: .regularExpression) != nil
    }
}

enum FinderAction: String, Codable, CaseIterable {
    case zip, rar, compress, here, folder, choose, test

    static func available(for selection: [URL]) -> [FinderAction] {
        guard !selection.isEmpty, selection.allSatisfy(\.isFileURL) else { return [] }
        if selection.allSatisfy({ !$0.hasDirectoryPath && ArchiveNames.isArchive($0.path) }) {
            return [.folder, .here, .choose, .test]
        }
        return [.zip, .rar, .compress]
    }

    func title(for selection: [URL], turkish tr: Bool) -> String {
        switch self {
        case .zip: return tr ? "MacRAR Plus ile ZIP Yap" : "Create ZIP with MacRAR Plus"
        case .rar: return tr ? "MacRAR Plus ile RAR Yap" : "Create RAR with MacRAR Plus"
        case .compress: return tr ? "MacRAR Plus ile Sıkıştır…" : "Compress with MacRAR Plus…"
        case .here: return tr ? "Buraya Çıkart" : "Extract Here"
        case .choose: return tr ? "Şuraya Çıkart…" : "Extract To…"
        case .test: return tr ? (selection.count == 1 ? "Arşivi Test Et" : "Arşivleri Test Et") : "Test Archive Integrity"
        case .folder:
            guard selection.count == 1, let url = selection.first else {
                return tr ? "Ayrı Klasörlere Çıkart" : "Extract to Separate Folders"
            }
            let name = ArchiveNames.folderName(for: url.path)
            guard !name.isEmpty, name.count <= 34, name.rangeOfCharacter(from: .controlCharacters) == nil else {
                return tr ? "Klasöre Çıkart" : "Extract to Folder"
            }
            return tr ? "“\(name)” Klasörüne Çıkart" : "Extract to “\(name)”"
        }
    }
}

extension ArchiveNames {
    static func folderName(for archive: String) -> String {
        let ns = archive as NSString
        var base = (ns.deletingPathExtension as NSString).lastPathComponent
        // çok parçalı arşivlerde "ad.part1" → "ad", "ad.7z.001" → "ad"
        if let r = base.range(of: #"\.part\d+$"#, options: [.regularExpression, .caseInsensitive]) { base.removeSubrange(r) }
        if ns.pathExtension.range(of: #"^\d{3,}$"#, options: .regularExpression) != nil {
            base = (base as NSString).deletingPathExtension
        }
        // ad.tar.gz → ad
        if base.lowercased().hasSuffix(".tar") { base = String(base.dropLast(4)) }
        if base.isEmpty || base == "." || base == ".." { return "Archive" }
        return base
    }
}

// Only a request created in the extension's private temporary directory is
// eligible. Files from mail, downloads, shared volumes, etc. are never commands.
struct FinderRequest: Codable {
    static let suffix = "macrarfinder"
    static let limit = 16 * 1024 * 1024
    static var inbox: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/local.macrarplus.finder/Data/tmp", isDirectory: true)
    }

    // Only the random request ID travels through Launch Services. A URL
    // alone cannot specify a command or any user-selected path.
    static func link(for job: URL) -> URL {
        URL(string: "macrarplus-finder://dispatch/" + job.deletingPathExtension().lastPathComponent)!
    }

    static func consumeLink(_ link: URL, in folder: URL = inbox) -> Self? {
        guard let id = UUID(uuidString: link.lastPathComponent),
              link.absoluteString == "macrarplus-finder://dispatch/" + id.uuidString else { return nil }
        let job = folder.appendingPathComponent(id.uuidString).appendingPathExtension(suffix)
        return consume(job, in: folder)
    }

    let action: FinderAction
    let paths: [String]

    func write(to folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("tmp", isDirectory: true)) throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(Self.suffix)
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.limit else { throw CocoaError(.fileReadTooLarge) }
        let fd = Darwin.open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: data)
            try file.close()
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    static func consume(_ url: URL, in folder: URL = inbox, now: Date = Date()) -> Self? {
        guard url.isFileURL, url.deletingLastPathComponent().path == folder.path,
              url.pathExtension == suffix,
              UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil else { return nil }
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
              unlink(url.path) == 0, info.st_size > 0, info.st_size <= limit,
              abs(now.timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec)) <= 120 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? file.read(upToCount: limit), data.count == info.st_size,
              let job = try? JSONDecoder().decode(Self.self, from: data), !job.paths.isEmpty,
              job.paths.allSatisfy({ $0.hasPrefix("/") && !$0.utf8.contains(0) }) else { return nil }
        return job
    }
}
