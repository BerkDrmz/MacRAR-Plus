import Foundation

func checkZIPLinks(_ root: URL) throws {
    let zip = list("project.zip")
    let link = "src/.bin/demo", target = "src/paket/çalıştır.js"
    check(zip.zipLinkNames == [link] && !zip.supportsModification, "ZIP links make the workspace read-only")
    check(waitBool { done in
        Ops.listAsync(archive: zip.path, password: nil) { info, _ in done(info?.zipLinkNames == [link]) }
    }, "Workspace opens a ZIP containing a relative file link")
    check(rejects { try ArchiveSafety.validateEntries(zip.entries) }, "ZIP links remain prohibited in generic and mutation checks")
    check(rejects { try ArchiveSafety.validateListing(list("links.tar")) }, "Other archive formats stay strict")
    var stale = zip
    stale.revision = nil
    check(rejects { try ArchiveSafety.validateListing(stale) }, "ZIP links need a verified listing")
    var conflict = zip
    conflict.entries.append(ArchiveEntry(name: link + "/file", isDirectory: false))
    check(rejects { try ArchiveSafety.validateListing(conflict) }, "Link cannot also be a parent")
    conflict = zip
    conflict.entries.append(ArchiveEntry(name: link.uppercased(), isDirectory: false))
    check(rejects { try ArchiveSafety.validateListing(conflict) }, "Link reserves its case-insensitive name")
    let partial = root.appendingPathComponent("link-selection")
    func extract(_ names: [String], _ dest: URL) -> Bool {
        waitBool { done in
            Ops.extract(info: zip, names: names, dest: dest.path, password: nil, host: nil, quiet: true) { ok, _ in done(ok) }
        }
    }
    check(!extract([link], partial) && !fm.fileExists(atPath: partial.path), "A link never imports an unselected file")
    check(extract([target, link], partial), "Selected link and file extract together")
    check(try fm.destinationOfSymbolicLink(atPath: partial.appendingPathComponent(link).path) == "../paket/çalıştır.js",
          "Relative Unicode target retained")
    check(!fm.fileExists(atPath: partial.appendingPathComponent("src/other.txt").path), "Link selection stays exact")
    let existing = root.appendingPathComponent("link-existing")
    try fm.createDirectory(at: existing, withIntermediateDirectories: false)
    check(zip.extractionDestination(existing.path, isParent: true, names: ["src"]) == existing.appendingPathComponent("project").path,
          "Folder panel uses a fresh child for a project selection")
    check(zip.extractionDestination(existing.path, isParent: true, names: [target]) == existing.path,
          "An ordinary selection keeps the destination")
    check(!extract(["src"], existing), "Internal extraction will not merge links into an existing tree")
    check(extract([target], existing), "Ordinary files can still be extracted independently")
    check(try String(contentsOf: existing.appendingPathComponent(target)) == "file content", "Ordinary file is unchanged")
    let token = TaskCancellation()
    token.cancel()
    let unused = root.appendingPathComponent("cancelled-links")
    check(rejects { _ = try ZIPFileLink.prepare(zip.entries, archive: zip.path, destination: unused.path, token: token) },
          "Cancelled link preflight does not start a writer")

    let sidecars = list("sidecars.zip")
    let merge = root.appendingPathComponent("metadata-merge")
    try fm.createDirectory(at: merge.appendingPathComponent("__MACOSX/Folder"), withIntermediateDirectories: true)
    check(waitBool { done in
        Ops.extract(info: sidecars, names: nil, dest: merge.path, password: nil, host: nil, quiet: true) { ok, _ in done(ok) }
    }, "Finder ZIP with AppleDouble names extracts into existing directories")
    let hidden = merge.appendingPathComponent("__MACOSX/Folder/._öğe.txt")
    check(try String(contentsOf: hidden) == "metadata", "Nested AppleDouble bytes survive merge")
    check(try String(contentsOf: merge.appendingPathComponent("._root")) == "user data", "Top-level ._ file is retained")
    let before = try TransferRevision.read(merge)
    try Data("edit".utf8).write(to: hidden)
    check(try TransferRevision.read(merge) != before, "Rollback notices edits to hidden metadata")
    check(rejects { try ArchiveSafety.validateExtracted(merge, entries: sidecars.entries) }, "Wrong sidecar size is rejected")
    try fm.removeItem(at: hidden)
    check(rejects { try ArchiveSafety.validateExtracted(merge, entries: sidecars.entries) }, "Missing sidecar is rejected")
    let visible = merge.appendingPathComponent("Folder/öğe.txt")
    try fm.createSymbolicLink(at: hidden, withDestinationURL: visible)
    check(rejects { try ArchiveSafety.validateStaging(merge) }, "A ._ name cannot conceal an unplanned symlink")
    try fm.removeItem(at: hidden)
    try fm.linkItem(at: visible, to: hidden)
    check(rejects { try ArchiveSafety.validateStaging(merge) }, "A ._ name cannot conceal a hard link")
}
