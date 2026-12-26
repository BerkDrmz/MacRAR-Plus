import AppKit

func runFinderMenuChecks() throws {
    let zip = URL(fileURLWithPath: "/tmp/Doğa & ders.ZIP", isDirectory: false)
    let file = URL(fileURLWithPath: "/tmp/İkinci belge.txt", isDirectory: false)
    let rar = URL(fileURLWithPath: "/tmp/Deneme.part02.rar", isDirectory: false)
    let dir = URL(fileURLWithPath: "/tmp/Klasör.zip", isDirectory: true)
    let compression: [FinderAction] = [.zip, .rar, .compress]
    let extraction: [FinderAction] = [.folder, .here, .choose, .test]
    check(FinderAction.available(for: []).isEmpty, "No Finder actions for empty selections")
    check(FinderAction.available(for: [dir]) == compression, "A folder named .zip is a compression source")
    check(FinderAction.available(for: [zip, file]) == compression, "Mixed selection is compressed together")
    check(FinderAction.available(for: [file]) == compression, "Ordinary files have three direct compression commands")
    check(FinderAction.available(for: [zip, rar]) == extraction, "Archive-only selections offer extraction and integrity tests")
    check(FinderAction.available(for: [URL(string: "https://example.invalid/a.zip")!]).isEmpty, "Finder ignores non-file URLs")
    check(FinderAction.folder.title(for: [rar], turkish: true).contains("“Deneme”"), "Split archive target displayed without part suffix")
    check(FinderAction.folder.title(for: [zip, rar], turkish: true) == "Ayrı Klasörlere Çıkart", "Multi-archive target label")
    check(ArchiveNames.folderName(for: "/tmp/test.tar.gz") == "test", "Compound extension removed from folder")
    check(ArchiveNames.folderName(for: "/tmp/...part1.rar") == "Archive", "Folder names cannot resolve to the parent")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    for action in FinderAction.allCases {
        let names = [file.path, zip.path, "/tmp/--test", "/tmp/a\nb"]
        let url = try FinderRequest(action: action, paths: names).write(to: folder)
        check(FinderRequest.consume(url) == nil, "Ignore external Finder request")
        let link = FinderRequest.link(for: url)
        check(!link.absoluteString.contains(file.lastPathComponent), "Finder URL omits user paths")
        check(FinderRequest.consumeLink(URL(string: link.absoluteString + "?extra=1")!, in: folder) == nil, "Ignore injected URL parameters")
        let decoded = FinderRequest.consumeLink(link, in: folder)
        check(decoded?.action == action && decoded?.paths == names, "Finder \(action.rawValue) preserves filename boundaries")
        check(FinderRequest.consume(url, in: folder) == nil, "No request replay")
    }
    for paths in [[], ["relative"], ["/tmp/ok", "bad"], ["/tmp/file\0.txt"]] {
        let request = try FinderRequest(action: .zip, paths: paths).write(to: folder)
        check(FinderRequest.consume(request, in: folder) == nil, "Reject invalid Finder selection")
    }
    let stale = try FinderRequest(action: .zip, paths: [file.path]).write(to: folder)
    check(FinderRequest.consume(stale, in: folder, now: Date().addingTimeInterval(130)) == nil, "Expired Finder request")
    let original = try FinderRequest(action: .zip, paths: [file.path]).write(to: folder)
    let symlink = folder.appendingPathComponent(UUID().uuidString + ".macrarfinder")
    try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: original)
    check(FinderRequest.consume(symlink, in: folder) == nil && fm.fileExists(atPath: original.path), "Reject symlinked requests")
    check(QuickActions.actions.contains { $0.flag == "--compress-zip" }, "ZIP quick action does not depend on debug flags")
    if case .compress(let paths, let format) = Command(finder: .zip, files: [file.path]) {
        check(paths == [file.path] && format == .zip, "One-click ZIP overrides remembered compression format")
    } else { check(false, "ZIP mapped to wrong command") }

    let fileA = folder.appendingPathComponent("Birinci.txt")
    let fileB = folder.appendingPathComponent("İkinci.txt")
    try Data("first".utf8).write(to: fileA)
    try Data("second".utf8).write(to: fileB)
    let cold = AppDelegate()
    let firstJob = try FinderRequest(action: .zip, paths: [fileA.path]).write(to: folder)
    cold.receiveFinderLink(FinderRequest.link(for: firstJob), in: folder)
    check(cold.headless && !fm.fileExists(atPath: firstJob.path), "A cold Finder request runs in a dedicated command session")

    let oldDelegate = AppDelegate.shared
    let oldMenu = NSApp.mainMenu
    let session = AppDelegate()
    AppDelegate.shared = session
    defer {
        for controller in session.windows { controller.window?.close() }
        NSApp.mainMenu = oldMenu
        AppDelegate.shared = oldDelegate
    }
    session.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    let originalWindow = session.windows.first
    let lateA = try FinderRequest(action: .zip, paths: [fileA.path]).write(to: folder)
    let lateB = try FinderRequest(action: .zip, paths: [fileB.path]).write(to: folder)
    for job in [lateA, lateA, lateB] {
        session.receiveFinderLink(FinderRequest.link(for: job), in: folder)
    }
    check(!session.headless && !fm.fileExists(atPath: lateA.path) && !fm.fileExists(atPath: lateB.path),
          "A running document session consumes late Finder requests without switching to command mode")
    let outputs = [fileA, fileB].map { $0.deletingPathExtension().appendingPathExtension("zip") }
    let deadline = Date().addingTimeInterval(20)
    while Date() < deadline && (TaskCenter.shared.hasActiveTasks || outputs.contains(where: { !fm.fileExists(atPath: $0.path) })) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    check(outputs.allSatisfy { fm.fileExists(atPath: $0.path) }, "Both queued Finder ZIP requests complete")
    let archives = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "zip" }
    check(archives.count == 2, "Duplicate delivery does not repeat a Finder command")
    check(originalWindow != nil && session.windows.count == 1 && session.windows.first === originalWindow, "Late Finder commands preserve existing windows")
}
