import AppKit
import IOKit.ps

final class TaskCancellation {
    private let lock = NSLock()
    private var stopped = false
    private var cancellationHandler: (() -> Void)?
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func cancel() {
        lock.lock(); stopped = true; let handler = cancellationHandler; lock.unlock(); handler?()
    }
    func onCancel(_ handler: @escaping () -> Void) {
        lock.lock(); cancellationHandler = handler; let alreadyStopped = stopped; lock.unlock()
        if alreadyStopped { handler() }
    }
    func clearHandler() { lock.lock(); cancellationHandler = nil; lock.unlock() }
    func check() throws { if cancelled { throw CocoaError(.userCancelled) } }
}

/// Finder preparation and commit often finish before a window could appear.
/// Delay creating AppKit controls as well as showing them.
final class TaskProgress {
    private var panel: ProgressPanel?
    private var pending: DispatchWorkItem?
    private var latest: (file: String, fraction: Double)?
    private var lastUpdate = -Double.infinity
    private var displayedFile: String?

    init(title: String, host: NSWindow?, token: TaskCancellation, file: String? = nil, delay: TimeInterval = 0) {
        let show = DispatchWorkItem { [weak self] in
            guard let self, !token.cancelled else { return }
            let panel = ProgressPanel(title: title)
            self.panel = panel
            if let latest = self.latest {
                panel.setFile(latest.file)
                panel.setFraction(latest.fraction)
            } else if let file { panel.setFile(file) }
            panel.onCancel = { token.cancel() }
            panel.show(on: host)
        }
        if delay > 0 {
            pending = show
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: show)
        } else { show.perform() }
    }

    func update(file: String, fraction: Double) {
        latest = (file, fraction)
        guard let panel else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastUpdate >= 0.05 || fraction >= 1 else { return }
        lastUpdate = now
        if displayedFile != file {
            panel.setFile(file)
            displayedFile = file
        }
        panel.setFraction(fraction)
    }

    func dismiss() {
        pending?.cancel()
        pending = nil
        panel?.onCancel = nil
        panel?.dismiss()
        panel = nil
    }
}

/// Event-driven tracking: no timers, polling or work while the app is idle.
final class TaskCenter {
    static let shared = TaskCenter()
    private var active: [UUID: () -> Void] = [:]
    private var activity: NSObjectProtocol?
    var hasActiveTasks: Bool { !active.isEmpty }
    func begin(cancel: @escaping () -> Void) -> UUID {
        if active.isEmpty { activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "User-requested archive operation") }
        let id = UUID(); active[id] = cancel; return id
    }
    func finish(_ id: UUID) {
        active.removeValue(forKey: id)
        if active.isEmpty, let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
    }
    func cancelAll() { Array(active.values).forEach { $0() } }

    @discardableResult
    func work<T>(title: String, host: NSWindow?, commitsChanges: Bool = false, progressDelay: TimeInterval = 0,
                 discardCancelledResult: ((T) -> Void)? = nil,
                 body: @escaping (TaskCancellation) throws -> T,
                 completion: @escaping (Result<T, Error>) -> Void) -> TaskCancellation {
        let token = TaskCancellation()
        let id = begin { token.cancel() }
        let panel = TaskProgress(title: title, host: host, token: token, delay: progressDelay)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try token.check(); return try body(token) }
            DispatchQueue.main.async {
                var delivered = result
                // Preparation can finish just before Cancel reaches the main queue.
                // Stop the next stage, but preserve success after a completed commit.
                if !commitsChanges, token.cancelled, case .success(let value) = result {
                    discardCancelledResult?(value)
                    delivered = .failure(CocoaError(.userCancelled))
                }
                panel.dismiss(); self.finish(id); completion(delivered)
            }
        }
        return token
    }
}

enum EnergyMode: String, CaseIterable {
    case economy, balanced, fast
    var title: String {
        switch self {
        case .economy: return P("Pil dostu", "Energy saver")
        case .balanced: return P("Dengeli", "Balanced")
        case .fast: return P("Hızlı", "Fast")
        }
    }
}

enum EnergyPolicy {
    static var constrained: Bool {
        let system = ProcessInfo.processInfo
        return system.isLowPowerModeEnabled || system.thermalState == .serious || system.thermalState == .critical
    }
    static var mode: EnergyMode {
        get { EnergyMode(rawValue: UserDefaults.standard.string(forKey: "plus.energy") ?? "economy") ?? .economy }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "plus.energy") }
    }
    static var threads: Int {
        let system = ProcessInfo.processInfo
        if constrained { return 1 }
        switch mode {
        case .economy: return 1
        case .balanced: return min(4, max(1, system.activeProcessorCount / 2))
        case .fast: return min(8, system.activeProcessorCount)
        }
    }
    // Digest workers are separate from the archive engine. Keep explicit
    // energy preferences and use the serial path on battery or under pressure.
    static var verificationWorkers: Int {
        guard !constrained,
              let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let supply = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue(),
              supply as String == kIOPSACPowerValue else { return 1 }
        if UserDefaults.standard.string(forKey: "plus.energy") != nil {
            return min(4, threads)
        }
        return min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))
    }
    static var decodeWorkers: Int {
        let cap = verificationWorkers
        guard cap > 1 else { return 1 }
        if UserDefaults.standard.string(forKey: "plus.energy") != nil { return threads }
        return min(8, ProcessInfo.processInfo.activeProcessorCount)
    }
    static var dictionaryMiB: Int? {
        if constrained { return 16 }
        switch mode { case .economy: return 16; case .balanced: return 64; case .fast: return nil }
    }
}
