import Foundation

func runFilteredExtractionChecks(info: ArchiveInfo, root: URL) throws {
    let tree = Node.buildTree(info.entries)
    var rows: [Node] = []
    tree.flatten(into: &rows)
    let model = WorkspaceModel()
    model.update(info)
    var requests: [String] = []
    model.extractAll = { requests.append("all") }
    model.extractSelected = { requests.append("selection") }
    model.extractMatches = { requests.append("matches") }
    model.searchPending = true
    model.extractCurrent()
    check(requests.isEmpty, "Typing a filter cannot accidentally extract the whole archive")
    model.searchPending = false
    model.matches = MatchingFiles([])
    model.extractCurrent()
    model.matches = MatchingFiles(rows.filter(\.isDir))
    model.extractCurrent()
    check(!model.canExtract && requests.isEmpty, "Empty and folder-only filters never fall back to all files")
    let query = ArchiveQuery("Design -brief")
    let filtered = rows.filter {
        query.matches(path: $0.path, size: $0.totalSize, modified: "", directory: $0.isDir)
    }
    let files = MatchingFiles(filtered)
    model.matches = files
    model.extractCurrent()
    model.selectionCount = 1
    model.extractCurrent()
    model.selectionCount = 0
    model.matches = nil
    model.extractCurrent()
    check(requests == ["matches", "selection", "all"], "Extract respects filtered results, explicit selection and reset")
    let expected = info.entries.filter { !$0.isDirectory && !$0.name.contains("brief") }
    check(filtered.contains(where: \.isDir) && Set(files.paths) == Set(expected.map(\.name)), "Matched folders cannot include excluded children")
    check(files.size == expected.reduce(Int64(0)) { $0 + $1.size }, "Filtered byte total counts only the matching files once")
    let docs = MatchingFiles(rows.filter { $0.entry.map(FileCategory.documents.matches) == true })
    check(docs.paths.count == 4 && docs.paths.contains("Design Kit/Documents/Başlangıç rehberi.md"), "Category filtering keeps Unicode paths and literal names")

    let output = root.appendingPathComponent("filtered-files")
    let ok = waitBool { done in
        Ops.extract(info: info, names: files.paths, dest: output.path, password: nil, host: nil, quiet: true) { ok, _ in done(ok) }
    }
    check(ok, "Filtered ZIP extraction completed through normal preflight and staging")
    try ArchiveSafety.validateExtracted(output, entries: expected)
    for entry in expected {
        let extracted = try Data(contentsOf: output.appendingPathComponent(entry.name))
        check(try extracted == Data(contentsOf: root.appendingPathComponent(entry.name)), "Filtered extraction preserved " + entry.name)
    }
    check(!FileManager.default.fileExists(atPath: output.appendingPathComponent("Design Kit/Documents/Product brief.txt").path), "Excluded sibling stays out of the destination")

    for (archive, password) in [("test.rar", nil), ("bundle.tar.gz", nil), ("secret.7z", "test-secret")] as [(String, String?)] {
        let source = list(archive, password: password)
        let archiveTree = Node.buildTree(source.entries)
        var nodes: [Node] = []
        archiveTree.flatten(into: &nodes)
        let code = MatchingFiles(nodes.filter { $0.entry.map(FileCategory.code.matches) == true })
        let codeOutput = root.appendingPathComponent("filtered-" + archive + "-output")
        check(code.paths.count == 2, "Code category finds two files in " + archive)
        let completed = waitBool { done in
            Ops.extract(info: source, names: code.paths, dest: codeOutput.path, password: password, host: nil, quiet: true) { ok, _ in done(ok) }
        }
        check(completed, "Filtered extraction through staging for " + archive)
        try ArchiveSafety.validateExtracted(codeOutput, entries: source.entries.filter(FileCategory.code.matches))
        for path in code.paths {
            let actual = try Data(contentsOf: codeOutput.appendingPathComponent(path))
            let original = root.appendingPathComponent("Design Kit/Code").appendingPathComponent((path as NSString).lastPathComponent)
            check(try actual == Data(contentsOf: original), "Filtered bytes match " + archive + " / " + path)
        }
    }

    let many = (0..<10_000).map { ArchiveEntry(name: "dir\($0)/a.txt", isDirectory: false, encrypted: $0 == 3) }
    let large = ArchiveInfo(path: "test.zip", kind: .other, details: "", entries: many)
    let names = stride(from: 0, to: many.count, by: 2).map { many[$0].name }
    try ArchiveSafety.validateSelection(large, names: names)
    check(ArchiveSafety.selectedEntries(large, names: names).map(\.name) == names, "Thousands of matches preserve listing order and exact boundaries")
    check(!Ops.needsPassword(info: large, names: names) && Ops.needsPassword(info: large, names: ["dir3"]), "Only selected encrypted files and subtrees require passwords")
    try ArchiveSafety.validateSelection(large, names: ["dir3", "dir3/a.txt"])
    check(rejects { try ArchiveSafety.validateSelection(large, names: ["dir3", "dir3/missing.txt"]) }, "A matching ancestor cannot hide a stale selection")
}
