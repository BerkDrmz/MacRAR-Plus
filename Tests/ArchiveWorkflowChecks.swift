import AppKit

func runArchiveWorkflowChecks(root: URL) throws {
    let fm = FileManager.default
    check(Fmt.size(0) == P("0 bayt", "0 bytes"), "Empty files use a numeric byte count")
    let sample = "Type = zip\n\n----------\nPath = Ad = Başlık.txt\nSize = 7\nPacked Size = 5\nCRC = 01234567\nEncrypted = +\nMethod = Store\n   \nPath = second.txt\nSize = 0\n"
    let parsed = RarRunner.parse7zListing(sample, path: "sample.zip")
    check(parsed.entries.count == 2 && parsed.entries[0].name == "Ad = Başlık.txt", "Listing parser preserves a separator inside a Unicode name")
    check(parsed.entries[0].encrypted && parsed.entries[0].crc == "01234567" && parsed.entries[0].compression == "Store", "Parser keeps encryption, checksum and method")
    check(!parsed.entries[1].encrypted && parsed.entries[1].crc.isEmpty && parsed.entries[1].packedSize == 0, "Listing fields do not leak into the next record")
    let zip = root.appendingPathComponent("Design Kit.zip")
    let rar = root.appendingPathComponent("test.rar")
    let metadata = try FileRevision.read(zip)
    let originalAttributes = try fm.attributesOfItem(atPath: zip.path)
    check(metadata.size == (originalAttributes[.size] as? NSNumber)?.uint64Value &&
          metadata.inode == (originalAttributes[.systemFileNumber] as? NSNumber)?.uint64Value &&
          archiveSize(zip.path) == Int64(metadata.size), "ZIP status preserves byte count and file identity")
    check(abs(metadata.modified.timeIntervalSince(originalAttributes[.modificationDate] as! Date)) < 0.000001,
          "ZIP status preserves modification time")
    let linkedParent = root.appendingPathComponent("linked-archive-folder", isDirectory: true)
    try fm.createSymbolicLink(at: linkedParent, withDestinationURL: root)
    defer { try? fm.removeItem(at: linkedParent) }
    check(rejects { try ArchiveSafety.rejectLinks(in: linkedParent.appendingPathComponent(zip.lastPathComponent)) },
          "An existing ZIP through a symlinked parent is still refused")
    check(rejects { try ArchiveSafety.rejectLinks(in: linkedParent.appendingPathComponent("missing.zip")) },
          "A new ZIP cannot be written through a linked directory")
    let missing = root.appendingPathComponent("new-archive-folder/new.zip")
    try ArchiveSafety.rejectLinks(in: missing)
    check(!fm.fileExists(atPath: missing.path), "Checking a future ZIP path does not create it")
    let invalid = root.appendingPathComponent(String(repeating: "z", count: 1100))
    check(rejects { try ArchiveSafety.rejectLinks(in: invalid) }, "An unreadable status is not treated as a missing output")
    check(waitBool { done in
        Ops.listAsync(archive: zip.path, password: nil) { listing, _ in
            done(listing?.fileCount == 8 && listing?.revision?.parts.first?.content.metadata == metadata)
        }
    }, "Async ZIP loading returns the file list and the checked revision")
    let dest = root.appendingPathComponent("source-protection", isDirectory: true)
    let stage = dest.appendingPathComponent("stage", isDirectory: true)
    try fm.createDirectory(at: stage, withIntermediateDirectories: true)
    let source = dest.appendingPathComponent("nested.zip")
    try fm.copyItem(at: zip, to: source)
    let original = try Data(contentsOf: source)
    let inner = Data("inner".utf8)
    try inner.write(to: stage.appendingPathComponent("nested.zip"))
    let file = ArchiveEntry(name: "nested.zip", isDirectory: false, size: Int64(inner.count))
    let info = ArchiveInfo(path: source.path, kind: .other, details: "", entries: [file])
    let conflicts = try ArchiveCollision.find(entries: [file], destination: dest.path, protecting: info)
    check(conflicts.count == 1 && conflicts[0].protectsSource, "An archive cannot overwrite itself in its parent folder")
    check(conflicts[0].safeChoice(0) == 1 && conflicts[0].safeChoice(2) == 2, "Apply-all overwrite becomes rename for protected rows and skip remains available")
    check(rejects {
        try ArchiveSafety.commit(staging: stage, destination: dest, rename: false, policies: [file.name: .overwrite],
                                 requireCollisionDecision: true, protecting: info)
    }, "Commit independently rejects source overwrite")
    try ArchiveSafety.commit(staging: stage, destination: dest, rename: false, policies: [file.name: .rename],
                             requireCollisionDecision: true, protecting: info)
    check(try Data(contentsOf: source) == original, "Original archive bytes survive a name collision")
    check(try Data(contentsOf: dest.appendingPathComponent("nested 2.zip")) == inner, "Inner archive is placed with its new name")
    let first = dest.appendingPathComponent("multi.7z.001")
    let last = dest.appendingPathComponent("multi.7z.002")
    try inner.write(to: first)
    try original.write(to: last)
    let split = ArchiveInfo(path: first.path, kind: .other, details: "", entries: [], revision: try ArchiveRevision.read(first))
    let protected = ArchiveSourceFiles(split)
    check(protected.contains(first) && protected.contains(last), "Both the first and later volumes are protected")
    let alias = dest.appendingPathComponent("alias.zip")
    try fm.linkItem(at: last, to: alias)
    check(protected.contains(alias), "A hard link cannot bypass the source check")
    check(rejects { try ArchiveInventory.write(inner, to: alias, protecting: split) }, "Inventory export cannot replace a volume through its alias")

    let batch = BatchModel()
    batch.testing = true
    batch.add([zip.path, rar.path, rar.path])
    check(batch.items.count == 2, "Batch deduplicates paths in the same add operation")
    batch.items[0].finished = true
    batch.items[0].success = false
    batch.retryFailed()
    func waitUntil(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(20)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return condition()
    }
    check(waitUntil { !batch.running } && batch.items[0].success == true, "Retry processes a failed archive")
    check(!batch.items[1].finished && batch.items[1].success == nil, "Retry leaves an untouched queued archive alone")
    batch.start()
    batch.stopRequested = true
    check(waitUntil { !batch.running } && batch.items.allSatisfy { $0.status == P("Durduruldu", "Stopped") && $0.destination == nil }, "Stop during listing resets all scheduled rows and stale destinations")
    let empty = WorkspaceModel()
    empty.update(ArchiveInfo(path: first.path, kind: .other, details: "", entries: []))
    check(!empty.canExtract, "Empty archives do not offer extraction")
    let previous = AppDelegate.shared
    let delegate = AppDelegate()
    AppDelegate.shared = delegate
    defer {
        for controller in delegate.windows { controller.window?.close() }
        AppDelegate.shared = previous
    }
    let window = delegate.showEmptyWindow()
    delegate.openArchive(zip.path, reuse: window)
    delegate.openArchive(rar.path, reuse: window)
    delegate.openArchive(zip.path, reuse: window)
    check(delegate.windows.count == 2, "Multi-open reserves a loading window without duplicating the same path")
    check(waitUntil { delegate.windows.allSatisfy { $0.info != nil } }, "Both windows finish reading independently")
    check(Set(delegate.windows.compactMap { $0.info?.path }) == Set([zip.path, rar.path].map(AppDelegate.resolved)), "Each window displays the intended archive")
    func findOutline(_ view: NSView) -> NSOutlineView? {
        if let outline = view as? NSOutlineView { return outline }
        for child in view.subviews {
            if let result = findOutline(child) { return result }
        }
        return nil
    }
    guard let content = window.window?.contentView, let outline = findOutline(content) else {
        check(false, "Window needs a native file list")
        return
    }
    let search = NSSearchField()
    search.stringValue = "type:folder Documents"
    window.searchChanged(search)
    check(waitUntil { outline.isEnabled && outline.numberOfRows == 1 }, "Search narrows the real file list to one folder")
    outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    window.openSelected(nil)
    let current = outline.item(atRow: outline.selectedRow) as? Node
    check(current?.name == "Documents" && outline.isItemExpanded(current), "Open reveals and expands a filtered folder in the tree")
    search.stringValue = "no-such-file"
    window.searchChanged(search)
    window.clearSearch(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
    check(outline.isEnabled && outline.numberOfRows > 1, "Clearing a pending filter cannot be undone by the delayed search")
    let token = TaskCancellation()
    token.cancel()
    let node = Node(name: "file", path: "file", isDir: false)
    check(Node.matches([node], query: ArchiveQuery("file"), category: .all, token: token) == nil, "A cancelled background search does not return partial results")

    let largePath = root.appendingPathComponent("many-entries.zip").path
    delegate.openArchive(largePath, reuse: nil)
    guard let large = delegate.windows.last, let view = large.window?.contentView, let list = findOutline(view) else {
        check(false, "Missing large archive window")
        return
    }
    check(waitUntil { large.info?.fileCount == 2300 }, "Large native listing retains every UTF-8 path across pipe reads")
    search.stringValue = "type:file ext:txt 2299-"
    large.searchChanged(search)
    check(!list.isEnabled, "Pending search disables actions on stale rows")
    check(waitUntil { list.isEnabled && list.numberOfRows == 1 }, "Background search displays the matching row")
    check((list.item(atRow: 0) as? Node)?.path == "Belgeler/2299-Başlangıç.txt", "Background search returns the original Unicode path")
    large.findEmptyFiles(nil)
    large.clearSearch(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    let restored = list.item(atRow: 0) as? Node
    check(list.isEnabled && restored?.path == "Belgeler", "A stale background response cannot overwrite a cleared filter")
    check(list.isItemExpanded(restored) && list.numberOfRows == 2301, "Clearing the filter restores every row in the previously open folder")
    list.collapseItem(restored)
    large.findEmptyFiles(nil)
    check(waitUntil { list.isEnabled && list.numberOfRows == 0 }, "The empty file filter shows no matches in a nonempty listing")
    large.clearSearch(nil)
    check(list.numberOfRows == 1 && !list.isItemExpanded(restored), "Clearing search respects a deliberately collapsed folder")
}
