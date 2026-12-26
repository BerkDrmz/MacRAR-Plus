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

    let volumes = try (1...5).map { i -> URL in
        let part = dir.appendingPathComponent("probe.part\(i).rar")
        try (i == 1 ? payload : Data([UInt8(i)])).write(to: part)
        return part
    }
    let serial = try ArchiveRevision.readParts(volumes, workers: 1, cancelled: { false })
    let parallel = try ArchiveRevision.readParts(volumes, workers: 4, cancelled: { false })
    check(parallel == serial && parallel.map(\.name) == volumes.map(\.lastPathComponent),
          "Concurrent volume verification preserves every digest and the input order")
    // Use the startup volume even if the project itself is on an external drive.
    let scratch = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: scratch) }
    let guarded = try volumes.map { source -> URL in
        let target = scratch.appendingPathComponent(source.lastPathComponent)
        try fm.copyItem(at: source, to: target)
        return target
    }
    guard let watched = try ArchiveRevision.volumeURLs(guarded[0]) else { throw CocoaError(.fileReadUnknown) }
    let monitor = try VolumeWatch(guarded[0], files: watched, cancellation: TaskCancellation())
    try checkCompressedVolumes(in: scratch)
    check(Ops.FinderRead(.test([guarded[0].path])) == nil &&
          Ops.FinderRead(.extractHere([guarded[1].path])) == nil &&
          Ops.FinderRead(.extractFolder(guarded.map(\.path))) == nil,
          "Launch preparation only accepts a single first RAR volume for extraction")
    let read = Ops.FinderRead(.extractFolder([guarded[0].path]))
    check(read != nil && read?.ready.wait(timeout: .now() + 3) == .success && read?.listing == nil,
          "Small volumes return to ordinary verification after launch preparation")
    monitor.compareDuringExtraction()
    try monitor.verify(TaskCancellation())
    var protected = ArchiveInfo(path: guarded[0].path, kind: .rar, details: "", entries: [])
    protected.volumeWatch = monitor
    check(ArchiveSourceFiles(protected).contains(guarded[4]), "A watched later volume cannot be overwritten")
    let extra = scratch.appendingPathComponent("probe.part6.rar")
    try Data([6]).write(to: extra)
    check(rejects { try monitor.check() }, "Detect new volumes during extraction")
    try fm.removeItem(at: extra)
    let stop = TaskCancellation()
    stop.cancel()
    check(rejects { try monitor.verify(stop) }, "Cancel pending final verification")
    let originalDate = try FileRevision.read(guarded[4]).modified
    let writer = try FileHandle(forWritingTo: guarded[4])
    try writer.write(contentsOf: Data([42]))
    try writer.close()
    try fm.setAttributes([.modificationDate: originalDate], ofItemAtPath: guarded[4].path)
    check(rejects { try monitor.check() }, "Detect same-length writes to later volumes with restored mtime")
    check(rejects { try monitor.verify(TaskCancellation()) }, "A changed archive cannot pass final verification")
    let sample = scratch.appendingPathComponent("sample.bin")
    try Data([1, 2, 3]).write(to: sample)
    let handle = try FileHandle(forWritingTo: sample)
    try handle.seek(toOffset: 32 << 20)
    try handle.write(contentsOf: Data([4, 5, 6]))
    try handle.truncate(atOffset: (128 << 20) + 13)
    try handle.close()
    let stored = scratch.appendingPathComponent("stored.rar")
    check(RarRunner.run(.rar, ["a", "-m0", "-ma5", "-ep", "-pCheck", "--", stored.path, sample.path]).ok,
          "Build sparse stored RAR")
    guard case .ok(let listing) = RarRunner.list(stored.path, password: "Check"),
          let sparse = SparseRAR(listing) else { throw CocoaError(.fileReadCorruptFile) }
    let destination = scratch.appendingPathComponent("restored")
    try fm.createDirectory(at: destination, withIntermediateDirectories: false)
    let restored = destination.appendingPathComponent("sample.bin")
    let probe = SparseRAR.Probe(sparse, staging: destination)
    check(!probe.shouldSwitch(), "Ignore a file before UnRAR creates it")
    try payload.write(to: restored)
    check(!probe.shouldSwitch(), "Wait until enough output is available for sampling")
    let dense = try FileHandle(forWritingTo: restored)
    try dense.seekToEnd()
    for _ in 0..<7 { try dense.write(contentsOf: payload) }
    try dense.close()
    check(!probe.shouldSwitch() && !probe.triggered, "Dense output stays with the first UnRAR process")
    try fm.removeItem(at: restored)
    try fm.createSymbolicLink(at: restored, withDestinationURL: sample)
    check(!SparseRAR.Probe(sparse, staging: destination).shouldSwitch(), "Never sample a symbolic link")
    try fm.removeItem(at: restored)
    let success = try sparse.extract(stored.path, into: destination, password: "Check", token: TaskCancellation()) { _ in }
    check(success, "Sparse extraction succeeds with the correct password")
    let holes = SparseRAR.Probe(sparse, staging: destination)
    check(holes.shouldSwitch() && holes.triggered && !holes.shouldSwitch(),
          "Switch only once when initial output contains many zero blocks")
    var watchedListing = listing
    watchedListing.volumeWatch = monitor
    let stage = Ops.extractStages(info: watchedListing, names: nil, dest: destination.path, password: "Check", mode: .overwrite)[0]
    let flags = RarRunner.makeProcess(stage.tool, stage.args, cwd: nil).arguments ?? []
    check(flags.filter { $0.hasPrefix("-mt") } == ["-mt\(EnergyPolicy.verificationWorkers)"],
          "Watched extraction supplies one energy-aware UnRAR thread limit")
    check(try ContentRevision.read(restored).digest == ContentRevision.read(sample).digest,
          "Preserve leading data, interior data and an unaligned trailing hole")
    let status = try fileStatusWithoutFollowingLinks(restored)
    check(status.st_blocks * 512 < 1 << 20 && status.st_size == (128 << 20) + 13, "Sparse output avoids allocating zero blocks")
    check(try FileRevision.read(restored).modified == FileRevision.read(sample).modified, "Keep archive modification time")
    try fm.removeItem(at: restored)
    let bad = try sparse.extract(stored.path, into: destination, password: "Wrong", token: TaskCancellation()) { _ in }
    check(!bad && !fm.fileExists(atPath: restored.path), "A failed stream leaves no output")
    let cancel = TaskCancellation()
    check(rejects { _ = try sparse.extract(stored.path, into: destination, password: "Check", token: cancel) { _ in cancel.cancel() } },
          "Cancel a running sparse extraction")
    check(!fm.fileExists(atPath: restored.path), "A cancelled stream leaves no output")
    var unsafe = listing
    unsafe.entries[0].name = "*.bin"
    check(SparseRAR(unsafe) == nil, "Never stream a wildcard selection")
    unsafe = listing
    unsafe.details += ", solid"
    check(SparseRAR(unsafe) == nil, "Use the original extraction path for solid archives")
    let damaged = try FileHandle(forUpdating: stored)
    try damaged.seek(toOffset: 64 << 20)
    let byte = try damaged.read(upToCount: 1)![0]
    try damaged.seek(toOffset: 64 << 20)
    try damaged.write(contentsOf: Data([byte ^ 1]))
    try damaged.close()
    let corrupt = try sparse.extract(stored.path, into: destination, password: "Check", token: TaskCancellation()) { _ in }
    check(!corrupt && !fm.fileExists(atPath: restored.path), "Discard full-length output when UnRAR reports corrupt data")
    polls = 0
    do {
        _ = try ArchiveRevision.readParts(volumes, workers: 3) { polls += 1; return polls >= 2 }
        check(false, "Cancelled verification returned partial results")
    } catch let error as CocoaError where error.code == .userCancelled {
        check(true, "Cancellation stops concurrent verification")
    }
    try fm.removeItem(at: volumes[3])
    check(rejects { _ = try ArchiveRevision.readParts(volumes, workers: 4, cancelled: { false }) },
          "Concurrent verification propagates a missing volume error")

    let big = dir.appendingPathComponent("A.bin")
    let tail = dir.appendingPathComponent("Z-son-ö.txt")
    var bytes = Data(count: 5 * 256 * 1024 + 153)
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
                                      encryptNames: format.supportsEncryptNames, volumeSize: "256k")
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
        if format.isRar {
            let output = scratch.appendingPathComponent("store-reader")
            let piped = try StoredRARCommand.listing(parts[0], password: password, token: TaskCancellation())
            check(piped.headersEncrypted && piped.totalSize == listing.totalSize && piped.entries.map(\.name) == listing.entries.map(\.name),
                  "Stored RAR command lists all volumes using the password pipe")
            check(rejects { _ = try StoredRARCommand.listing(parts[0], password: "wrong", token: TaskCancellation()) },
                  "Stored RAR command rejects an incorrect password from the pipe")
            try fm.createDirectory(at: output, withIntermediateDirectories: false)
            let native = try StoredRAR(info: listing, files: parts.reversed(), password: password, token: TaskCancellation())
            try native.extract(to: output, workers: 4, token: TaskCancellation()) { _, _ in }
            check(try Data(contentsOf: output.appendingPathComponent(big.lastPathComponent)) == bytes,
                  "Stored RAR reader joins encrypted split file data in numeric order")
            check(try Data(contentsOf: output.appendingPathComponent(tail.lastPathComponent)) == note,
                  "Stored RAR reader preserves Unicode and discards only encryption padding")
            check(rejects { _ = try StoredRAR(info: listing, files: parts, password: "wrong", token: TaskCancellation()) },
                  "Stored RAR reader rejects a wrong password")
            check(rejects { _ = try StoredRAR(info: listing, files: Array(parts.dropFirst()), password: password, token: TaskCancellation()) },
                  "Stored RAR reader rejects missing volumes")
            var unsupported = listing
            unsupported.details += ", solid"
            check(rejects { _ = try StoredRAR(info: unsupported, files: parts, password: password, token: TaskCancellation()) },
                  "Solid RAR must stay on the bundled engine")
            let cancelled = TaskCancellation()
            let stopped = scratch.appendingPathComponent("cancelled-store")
            try fm.createDirectory(at: stopped, withIntermediateDirectories: false)
            check(rejects {
                try native.extract(to: stopped, workers: 2, token: cancelled) { _, _ in cancelled.cancel() }
            } && cancelled.cancelled && !fm.fileExists(atPath: stopped.appendingPathComponent(tail.lastPathComponent).path),
                  "Cancelling a stored RAR drains writes and skips remaining files")
            let blocked = scratch.appendingPathComponent("linked-store")
            try fm.createDirectory(at: blocked, withIntermediateDirectories: false)
            try fm.createSymbolicLink(at: blocked.appendingPathComponent(big.lastPathComponent), withDestinationURL: tail)
            check(rejects { try native.extract(to: blocked, workers: 2, token: TaskCancellation()) { _, _ in } }
                  && (try? Data(contentsOf: tail)) == note, "Stored RAR writer refuses existing output links")
            let copies = try parts.map { part -> URL in
                let copy = scratch.appendingPathComponent(part.lastPathComponent)
                try fm.copyItem(at: part, to: copy)
                return copy
            }
            func freshFolder(_ destination: URL, _ token: TaskCancellation, onProgress: () -> Void) throws -> URL {
                let family = try ArchiveRevision.volumeURLs(copies[0])!
                let watch = try VolumeWatch(copies[0], files: family, cancellation: token)
                return try StoredRARCommand.publish(listing, destination: destination, watch: watch,
                                                    password: password, workers: 2, token: token) { _, _ in
                    onProgress()
                }
            }
            let fresh = scratch.appendingPathComponent("new-folder")
            var prefix = Data(try Data(contentsOf: copies[0]).prefix(46))
            check(StoredRAR.needsHeaderPassword(prefix), "Recognize a validated encrypted RAR header before listing")
            prefix[8] ^= 1
            check(!StoredRAR.needsHeaderPassword(prefix) && !StoredRAR.needsHeaderPassword(Data(prefix.prefix(15))),
                  "Damaged and truncated headers stay on the normal listing path")
            let stop = TaskCancellation()
            check(rejects { _ = try freshFolder(fresh, stop) { stop.cancel() } } && stop.cancelled &&
                  !fm.fileExists(atPath: fresh.path), "Cancelled Finder extraction leaves no new folder")
            let marker = fresh.appendingPathComponent("existing")
            check(rejects {
                _ = try freshFolder(fresh, TaskCancellation()) {
                    if !fm.fileExists(atPath: fresh.path) {
                        try? fm.createDirectory(at: fresh, withIntermediateDirectories: false)
                        try? note.write(to: marker)
                    }
                }
            } && (try? Data(contentsOf: marker)) == note && (try? fm.contentsOfDirectory(atPath: fresh.path)) == ["existing"],
                  "Exclusive Finder publish preserves a folder created while extracting")
            try fm.removeItem(at: fresh)
            let published = try freshFolder(fresh, TaskCancellation()) {}
            check(try Data(contentsOf: published.appendingPathComponent(big.lastPathComponent)) == bytes,
                  "Fresh Finder folder contains the verified file")
            check(try !fm.contentsOfDirectory(atPath: scratch.path).contains(where: { $0.hasPrefix(".macrarplus-stage-") }),
                  "Finder publish removes all staging folders on success, cancellation and collision")
            let damagedReader = try StoredRAR(info: listing, files: copies, password: password, token: TaskCancellation())
            let modified = try FileHandle(forUpdating: copies[1])
            try modified.seek(toOffset: 4096)
            let original = try modified.read(upToCount: 1)![0]
            try modified.seek(toOffset: 4096)
            try modified.write(contentsOf: Data([original ^ 1]))
            let invalid = scratch.appendingPathComponent("corrupt-store")
            try fm.createDirectory(at: invalid, withIntermediateDirectories: false)
            check(rejects { try damagedReader.extract(to: invalid, workers: 2, token: TaskCancellation()) { _, _ in } },
                  "A changed packed CRC prevents publishing stored RAR output")
            try modified.close()
            let badHeader = try FileHandle(forUpdating: copies[0])
            try badHeader.seek(toOffset: 8)
            let firstCRC = try badHeader.read(upToCount: 1)![0]
            try badHeader.seek(toOffset: 8)
            try badHeader.write(contentsOf: Data([firstCRC ^ 1]))
            try badHeader.close()
            check(rejects { _ = try StoredRAR(info: listing, files: copies, password: password, token: TaskCancellation()) },
                  "Stored RAR checks header CRC before writing")
        }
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
