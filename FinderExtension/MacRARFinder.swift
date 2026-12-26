import FinderSync
import OSLog

@objc(MacRARFinder)
final class MacRARFinder: FIFinderSync {
    private let controller = FIFinderSyncController.default()
    private let log = Logger(subsystem: "local.macrarplus.finder", category: "menu")
    private let host = Bundle.main.bundleURL.deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private lazy var icon: NSImage? = {
        let file = host.appendingPathComponent("Contents/Resources/AppIcon.icns")
        guard let source = NSImage(contentsOf: file) else { return nil }
        return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
    }()

    override init() {
        super.init()
        controller.directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true),
                                    URL(fileURLWithPath: "/Volumes", isDirectory: true)]
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        guard kind == .contextualMenuForItems, let selection = controller.selectedItemURLs() else { return nil }
        let actions = FinderAction.available(for: selection)
        guard !actions.isEmpty else { return nil }
        let menu = NSMenu(title: "MacRAR Plus")
        for action in actions {
            let item = menu.addItem(withTitle: action.title(for: selection, turkish: L10n.isTurkish),
                                    action: selector(for: action), keyEquivalent: "")
            item.target = self
            item.image = icon
        }
        return menu
    }

    private func selector(for action: FinderAction) -> Selector {
        switch action {
        case .zip: return #selector(zip(_:))
        case .rar: return #selector(rar(_:))
        case .compress: return #selector(compress(_:))
        case .here: return #selector(here(_:))
        case .folder: return #selector(folder(_:))
        case .choose: return #selector(choose(_:))
        case .test: return #selector(test(_:))
        }
    }
    @objc private func zip(_ sender: Any?) { run(.zip) }
    @objc private func rar(_ sender: Any?) { run(.rar) }
    @objc private func compress(_ sender: Any?) { run(.compress) }
    @objc private func here(_ sender: Any?) { run(.here) }
    @objc private func folder(_ sender: Any?) { run(.folder) }
    @objc private func choose(_ sender: Any?) { run(.choose) }
    @objc private func test(_ sender: Any?) { run(.test) }

    private func run(_ action: FinderAction) {
        guard let urls = controller.selectedItemURLs(), FinderAction.available(for: urls).contains(action) else { return }
        do {
            // Only hand off the extension's own request. The host performs I/O.
            let job = try FinderRequest(action: action, paths: urls.map { $0.path }).write()
            let cfg = NSWorkspace.OpenConfiguration()
            // Use the existing document session when available. The app
            // serializes Finder jobs and consumes each request exactly once.
            cfg.createsNewApplicationInstance = false
            NSWorkspace.shared.open([FinderRequest.link(for: job)], withApplicationAt: host, configuration: cfg) { [log] _, error in
                if let error {
                    try? FileManager.default.removeItem(at: job)
                    log.error("Could not open Finder request, code \((error as NSError).code)")
                    NSSound.beep()
                }
            }
        } catch {
            log.error("Could not prepare Finder request, code \((error as NSError).code)")
            NSSound.beep()
        }
    }
}
