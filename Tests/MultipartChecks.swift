import AppKit
import CryptoKit

func runMultipartChecks(root: URL) throws {
    let dir = root.appendingPathComponent("multipart-checks")
    let erase = String(repeating: "\u{8}", count: 6) + "      " + String(repeating: "\u{8}", count: 6)
    let updates = Data(["  0% 4", " 32% 4", " 63% 4", " 92% 4", "ERROR: Wrong password : Çığ.txt"].joined(separator: erase).utf8)
    let chunks = [updates.prefix(11), updates.dropFirst(11).dropLast(), updates.suffix(1)]
    let text = String(decoding: chunks.reduce(into: Data()) { $0.append(RarJob.sevenZipProgressLines($1)) }, as: UTF8.self)
    let counters = text.split(separator: "\n").compactMap { $0.split(separator: "%").first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } }
    check(counters == [0, 32, 63, 92], "7z progress survives repeated in-place updates and split reads")
    check(text.hasSuffix("Çığ.txt") && RarResult(code: 2, output: text).wrongPassword, "7z progress preserves following diagnostics and UTF-8")
    let longRun = Data(String(repeating: " 42% 4" + erase, count: 512).utf8)
    check(RarJob.sevenZipProgressLines(longRun).split(separator: 10).allSatisfy { $0.count <= 6 }, "Long 7z updates cannot exhaust the partial-line limit")
    check(RarResult(code: 2, output: "  0% 1\u{8}\u{8}      \u{8}ERROR: Wrong password : A.bin").wrongPassword,
          "7-Zip password error after a raw progress counter")
    check(RarResult(code: 2, output: " 49% 2      ERROR: Wrong password : A.bin").wrongPassword,
          "7-Zip password error after a live progress counter")
    check(!RarResult(code: 2, output: " 49% 2      ERROR: CRC Failed : Wrong password.txt").wrongPassword,
          "CRC error with a password-like filename stays a CRC error")
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let multiBlock = dir.appendingPathComponent("multi-block.bin")
    var payload = Data(repeating: 0xa5, count: 2 * 1024 * 1024)
    payload.append(contentsOf: "end".utf8)
    try payload.write(to: multiBlock)
    let expected = Data(SHA256.hash(data: payload))
    check(try ContentRevision.read(multiBlock).digest == expected, "File verification includes the last partial block")
    check(try SourceManifest.collect([multiBlock.path]).archiveDigests[multiBlock.lastPathComponent] == expected,
          "Source verification includes the last partial block")
    var polls = 0
    do {
        _ = try ContentRevision.read(multiBlock) { polls += 1; return polls == 2 }
        check(false, "Cancellation between read buffers was ignored")
    } catch let error as CocoaError where error.code == .userCancelled {
        check(true, "File verification can be cancelled between read buffers")
    }

    let big = dir.appendingPathComponent("A.bin")
    let tail = dir.appendingPathComponent("Z-son-ö.txt")
    var bytes = Data(count: 180 * 1024)
    bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
    try bytes.write(to: big)
    let note = Data("last volume".utf8)
    try note.write(to: tail)
    let password = "Fixture-45!"
    for format in [ArchiveFormat.rar5, .zip, .sevenZip] {
        let folder = dir.appendingPathComponent(format.ext)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let options = CompressOptions(archivePath: folder.appendingPathComponent("valid." + format.ext).path,
                                      format: format, level: 0, password: password,
                                      encryptNames: format.supportsEncryptNames, volumeSize: "32k")
        var first = ""
        check(waitBool { done in
            Ops.compress(items: [big.path, tail.path], options: options, host: nil) { ok, path in
                first = path
                done(ok)
            }
        }, "Create encrypted multipart " + format.title)
        let parts = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
        check(parts.count >= 5 && parts.allSatisfy { Formats.firstVolume($0.path) == parts.first?.path },
              "Any part opens the same archive: " + format.title)
        if format.isRar {
            if case .wrongPassword = RarRunner.list(first, password: "incorrect") {
                check(true, "UnRAR password error takes precedence over secondary volume errors")
            } else { check(false, "UnRAR did not request a password retry") }
        }
        guard case .ok(let listing) = RarRunner.list(first, password: password) else { throw CocoaError(.fileReadCorruptFile) }
        if format == .sevenZip {
            check(listing.headersEncrypted, "Cached 7z password preserves encrypted header status")
            check(listing.entries.filter { $0.size > 0 }.allSatisfy { $0.compression.hasPrefix("Copy") },
                  "7z store mode does not compress even when dictionary limits are enabled")
            for supplied in [nil, "incorrect"] {
                if case .wrongPassword = RarRunner.list(first, password: supplied) {
                    check(true, "Protected split 7z names require a correct password")
                } else { check(false, "7z encrypted names did not require a correct password") }
            }
        }
        check(listing.fileCount == 2 && listing.totalSize == Int64(bytes.count + note.count) && listing.hasEncryptedFiles,
              "Listing includes last volume without duplicated fragments: " + format.title)
        check(listing.totalPacked >= bytes.count && listing.totalPacked <= listing.storedSize, "Count packed bytes across fragments: " + format.title)
        check(waitBool { done in
            Ops.listAsync(archive: first, password: password) { info, _ in
                done(info?.fileCount == 2 && info?.headersEncrypted == format.supportsEncryptNames &&
                     info?.entries.contains(where: { $0.name == tail.lastPathComponent }) == true)
            }
        }, "Window lists last volume: " + format.title)
        let output = folder.appendingPathComponent("chosen")
        let stored = listing.entries.first { $0.name == tail.lastPathComponent }!.name
        let alternate = stored.utf8.elementsEqual(stored.decomposedStringWithCanonicalMapping.utf8)
            ? stored.precomposedStringWithCanonicalMapping : stored.decomposedStringWithCanonicalMapping
        check(waitBool { done in
            Ops.extract(info: listing, names: [alternate], dest: output.path, password: password,
                        host: nil, quiet: true) { ok, _ in done(ok) }
        }, "Extract only a later volume entry: " + format.title)
        check(try Data(contentsOf: output.appendingPathComponent(tail.lastPathComponent)) == note &&
              !fm.fileExists(atPath: output.appendingPathComponent(big.lastPathComponent).path),
              "Selected extraction is exact: " + format.title)
        try fm.moveItem(at: parts[1], to: folder.appendingPathComponent("held"))
        if case .error = RarRunner.list(first, password: password) {
            check(true, "Missing middle volume is rejected: " + format.title)
        } else { check(false, "Incomplete archive must not appear valid: " + format.title) }
    }

    let visible = dir.appendingPathComponent("visible.7z")
    let options = CompressOptions(archivePath: visible.path, format: .sevenZip, level: 1, password: password)
    check(waitBool { done in
        Ops.compress(items: [big.path, tail.path], options: options, host: nil) { ok, _ in done(ok) }
    }, "7z data encryption without name encryption")
    guard case .ok(let publicNames) = RarRunner.list(visible.path, password: password) else { throw CocoaError(.fileReadCorruptFile) }
    check(!publicNames.headersEncrypted && publicNames.hasEncryptedFiles, "7z visible names stay visible with a supplied password")
    var returned = false
    check(waitBool { done in
        Ops.listForCommand(visible.path) { info, _ in
            done(returned && Thread.isMainThread && info?.fileCount == 2 && !TaskCenter.shared.hasActiveTasks)
        }
        returned = true
    }, "Finder listing returns asynchronously and releases its task before completion")
    check(waitBool { done in
        Ops.listForCommand(dir.appendingPathComponent("absent.7z").path) { info, _ in
            done(info == nil && !TaskCenter.shared.hasActiveTasks)
        }
    }, "Missing Finder input leaves no pending archive reads")

    check(waitBool { done in
        Ops.listAsync(archive: visible.path, password: password) { info, pw in
            done(info?.headersEncrypted == false && info?.hasEncryptedFiles == true && pw == password)
        }
    }, "7z listing retains the extraction password for data-only encryption")
    let invalid = "Details: RAR 5, volume 1\n\nName: a\nType: File\nSize: 8\nPacked size: 2\nRatio: -->\n"
    check(rejects { _ = try RarRunner.parseRarListing(invalid, path: "broken.rar") }, "Reject unfinished RAR fragments")
    let span = dir.appendingPathComponent("span.zip"), piece = dir.appendingPathComponent("span.z01")
    try note.write(to: span)
    try bytes.write(to: piece)
    check(Formats.isArchive(piece.path) && AppDelegate.dedupeVolumes([piece.path, span.path]) == [span.path],
          "Spanned ZIP pieces select the central directory once")
    let start = try ArchiveRevision.read(span)
    try note.write(to: piece)
    check(try start.parts.count == 2 && ArchiveRevision.read(span) != start, "Changes to .z01 invalidate an open ZIP")
}
