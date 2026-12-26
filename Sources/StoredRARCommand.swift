import Foundation
import Darwin

/// Noninteractive extraction to a new sibling folder. No dialogs, history,
/// existing destination merges or password arguments in the process list.
enum StoredRARCommand {
    private static let usage = "MacRARPlus --extract-stored [--password-stdin] FILE.part1.rar"

    static func run(_ args: [String]) -> Int32 {
        if args == ["--help"] { print(usage); return 0 }
        let stdinPassword = args.first == "--password-stdin"
        guard args.count == (stdinPassword ? 2 : 1), let file = args.last, !file.hasPrefix("-"),
              !stdinPassword || isatty(STDIN_FILENO) == 0 else {
            fputs(usage + "\n", stderr)
            return 64
        }
        let token = TaskCancellation()
        do {
            var password: String?
            if stdinPassword {
                var bytes = [UInt8]()
                while true {
                    let c = getchar()
                    if c == EOF || c == 10 { break }
                    guard c > 0, c != 13, bytes.count < 127 else { throw StoredRAR.Failure.unsupported }
                    bytes.append(UInt8(c))
                }
                guard !bytes.isEmpty, let value = String(bytes: bytes, encoding: .utf8) else { throw StoredRAR.Failure.invalid }
                password = value
            }
            let interrupts = [SIGINT, SIGTERM].map { number -> DispatchSourceSignal in
                signal(number, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
                source.setEventHandler { token.cancel() }
                source.resume()
                return source
            }
            defer { interrupts.forEach { $0.cancel() } }
            let result = try extract(URL(fileURLWithPath: file).standardizedFileURL, password: password, token: token)
            print(result.path)
            return 0
        } catch {
            fputs(error.localizedDescription + "\n", stderr)
            return token.cancelled ? 130 : 1
        }
    }

    static func listing(_ file: URL, password: String?, token: TaskCancellation) throws -> ArchiveInfo {
        try token.check()
        let flags = ["lt", "-v", "-y"] + (password == nil ? [] : ["-p"]) + ["--", file.path]
        let process = RarRunner.makeProcess(.unrar, flags, cwd: nil)
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        if let password {
            let input = Pipe()
            try input.fileHandleForWriting.write(contentsOf: Data((password + "\n").utf8))
            try input.fileHandleForWriting.close()
            process.standardInput = input
        }
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        token.onCancel { if process.isRunning { process.terminate() } }
        defer { token.clearHandler() }
        var data = Data()
        do {
            while let piece = try output.fileHandleForReading.read(upToCount: 65536), !piece.isEmpty {
                guard data.count + piece.count <= 16 << 20 else { throw StoredRAR.Failure.unsupported }
                data.append(piece)
                try token.check()
            }
        } catch {
            if process.isRunning { process.terminate() }
            try? output.fileHandleForReading.close()
            ended.wait()
            throw error
        }
        ended.wait()
        try token.check()
        guard process.terminationStatus == 0 else { throw StoredRAR.Failure.invalid }
        return try RarRunner.parseRarListing(String(decoding: data, as: UTF8.self), path: file.path)
    }

    static func extract(_ file: URL, password: String?, token: TaskCancellation) throws -> URL {
        try token.check()
        let parent = file.deletingLastPathComponent()
        let destination = URL(fileURLWithPath: Ops.folderNamedAfterArchive(file.path)).standardizedFileURL
        let workers = EnergyPolicy.verificationWorkers
        guard file.lastPathComponent.range(of: #"\.part0*1\.rar$"#, options: [.caseInsensitive, .regularExpression]) != nil,
              destination.deletingLastPathComponent().path == parent.path, workers > 1,
              let watch = VolumeWatch.start(file, cancellation: token) else { throw StoredRAR.Failure.unsupported }
        try ArchiveSafety.rejectLinks(in: destination)
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw POSIXError(.EEXIST) }
        let info = try listing(file, password: password, token: token)
        return try publish(info, destination: destination, watch: watch, password: password,
                           workers: workers, token: token) { _, _ in }
    }

    /// The command and Finder use the same private stage for a fresh folder.
    /// The final exclusive rename cannot merge with a newly appeared target.
    static func publish(_ info: ArchiveInfo, destination: URL, watch: VolumeWatch, password: String?,
                        workers: Int, token: TaskCancellation, progress: (String, Double) -> Void) throws -> URL {
        let parent = destination.deletingLastPathComponent()
        try token.check()
        try watch.check()
        let reader = try StoredRAR(info: info, files: watch.files, password: password, token: token)
        try ArchiveSafety.validateDestination(destination.path, entries: info.entries, cancelled: { token.cancelled })
        let stage = parent.appendingPathComponent(".macrarplus-stage-" + UUID().uuidString)
        guard mkdir(stage.path, 0o700) == 0 else { throw StoredRAR.Failure.io }
        var published = false
        defer { if !published { try? FileManager.default.removeItem(at: stage) } }
        watch.compareDuringExtraction()
        try reader.extract(to: stage, workers: workers, token: token, progress: progress)
        try watch.verify(token)
        try ArchiveSafety.validateExtracted(stage, entries: info.entries)
        try watch.check()
        try ArchiveSafety.publishNewFolder(stage, to: destination, token: token)
        published = true
        return destination
    }
}
