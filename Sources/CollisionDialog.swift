import AppKit

struct ArchiveCollision {
    let path: String
    let incomingSize: Int64
    let incomingDate: String
    let existingSize: Int64
    let existingDate: Date?
    let protectsSource: Bool
    func safeChoice(_ index: Int) -> Int { protectsSource && index == 0 ? 1 : index }

    static func find(entries: [ArchiveEntry], destination: String, protecting info: ArchiveInfo) throws -> [ArchiveCollision] {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: destination)
        let protectedFiles = ArchiveSourceFiles(info)
        return try entries.compactMap { entry in
            let url = base.appendingPathComponent(ArchiveSafety.relativePath(entry.name))
            guard fm.fileExists(atPath: url.path) else { return nil }
            let attributes = try fm.attributesOfItem(atPath: url.path)
            if entry.isDirectory, attributes[.type] as? FileAttributeType == .typeDirectory { return nil }
            return ArchiveCollision(path: entry.name, incomingSize: entry.size, incomingDate: entry.mtime,
                                    existingSize: (attributes[.size] as? NSNumber)?.int64Value ?? 0,
                                    existingDate: attributes[.modificationDate] as? Date,
                                    protectsSource: protectedFiles.contains(url, attributes: attributes))
        }
    }
}

final class CollisionDialog: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private var collisions: [ArchiveCollision] = []
    private var choices: [Int: Int] = [:]
    private var defaultChoice = 0
    private let all = NSPopUpButton()
    private let table = NSTableView()
    private let date = DateFormatter()
    private let titles = [L("Üzerine Yaz"), L("Yeniden Adlandır"), P("Atla", "Skip")]

    @objc private func applyAll() {
        defaultChoice = all.indexOfSelectedItem; choices.removeAll(); table.reloadData()
    }
    @objc private func changed(_ sender: NSPopUpButton) { choices[sender.tag] = sender.indexOfSelectedItem }
    func numberOfRows(in tableView: NSTableView) -> Int { collisions.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        if column?.identifier.rawValue == "action" {
            let popup = NSPopUpButton(frame: NSRect(x: 0, y: 18, width: 150, height: 28))
            popup.addItems(withTitles: titles)
            if collisions[row].protectsSource {
                popup.menu?.autoenablesItems = false
                popup.item(at: 0)?.isEnabled = false
                popup.toolTip = P("Kaynak arşiv korunuyor", "Source archive protected")
            }
            popup.selectItem(at: collisions[row].safeChoice(choices[row] ?? defaultChoice))
            popup.tag = row; popup.target = self; popup.action = #selector(changed)
            return popup
        }
        let id = NSUserInterfaceItemIdentifier("comparison")
        let cell = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView ?? NSTableCellView()
        if cell.textField == nil {
            let label = NSTextField(wrappingLabelWithString: "")
            label.frame = NSRect(x: 4, y: 6, width: 335, height: 56); label.autoresizingMask = [.width]
            label.font = .systemFont(ofSize: 11); label.maximumNumberOfLines = 3
            cell.addSubview(label); cell.textField = label; cell.identifier = id
        }
        let collision = collisions[row]
        let incoming = P("Arşiv: ", "Archive: ") + Fmt.size(collision.incomingSize) + " · " + collision.incomingDate
        let current = P("Hedef: ", "Destination: ") + Fmt.size(collision.existingSize) + " · " + (collision.existingDate.map(date.string) ?? "—")
        cell.textField?.stringValue = collision.path + "\n" + incoming + "\n" + current
        cell.toolTip = cell.textField?.stringValue
        return cell
    }
    static func run(_ collisions: [ArchiveCollision]) -> [String: ArchiveSafety.Collision]? {
        guard !collisions.isEmpty else { return [:] }
        let controller = CollisionDialog(); controller.collisions = collisions
        controller.date.dateStyle = .short; controller.date.timeStyle = .short
        let alert = NSAlert()
        alert.messageText = P("Aynı adlı dosyalar", "Files with the same name")
        alert.informativeText = P("Her dosya için karar verin. Arşiv ve hedef boyutları ile tarihlerini karşılaştırabilirsiniz.", "Choose an action for each file. Compare archive and destination sizes and dates.")
        if collisions.contains(where: \.protectsSource) {
            alert.informativeText = P("Kaynak arşiv ve parçaları korunuyor. Aynı adlı dosyaları yeniden adlandırabilir veya atlayabilirsiniz.", "The source archive and its volumes are protected. Rename or skip files that would replace them.")
        }
        controller.all.addItems(withTitles: controller.titles)
        let apply = NSButton(title: P("Tümüne uygula", "Apply to all"), target: controller, action: #selector(applyAll))
        let bar = NSStackView(views: [controller.all, apply]); bar.orientation = .horizontal
        let comparison = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("comparison")); comparison.width = 345
        let action = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("action")); action.width = 155
        controller.table.addTableColumn(comparison); controller.table.addTableColumn(action)
        controller.table.headerView = nil; controller.table.rowHeight = 72
        controller.table.usesAlternatingRowBackgroundColors = true
        controller.table.dataSource = controller; controller.table.delegate = controller
        let height = min(320, collisions.count * 74)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: height))
        scroll.hasVerticalScroller = true; scroll.documentView = controller.table
        let content = NSStackView(views: [bar, scroll]); content.orientation = .vertical; content.alignment = .leading
        content.frame = NSRect(x: 0, y: 0, width: 520, height: height + 40)
        scroll.widthAnchor.constraint(equalToConstant: 520).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: CGFloat(height)).isActive = true
        alert.accessoryView = content
        alert.addButton(withTitle: P("Devam et", "Continue")); alert.addButton(withTitle: L("İptal"))
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let policies: [ArchiveSafety.Collision] = [.overwrite, .rename, .skip]
        return Dictionary(collisions.enumerated().map { index, collision in
            let choice = collision.safeChoice(controller.choices[index] ?? controller.defaultChoice)
            return (collision.path, policies[choice])
        }, uniquingKeysWith: { _, last in last })
    }
}
