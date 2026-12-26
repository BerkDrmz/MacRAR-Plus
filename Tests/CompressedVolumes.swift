import Foundation

func checkCompressedVolumes(in scratch: URL) throws {
    let dir = scratch.appendingPathComponent("compressed")
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    // Mix literals, overlapping runs and long matches across file boundaries.
    var seed: UInt32 = 3251
    let block = Data((0..<65536).map { _ -> UInt8 in
        seed = seed &* 1664525 &+ 1013904223
        return UInt8(truncatingIfNeeded: seed >> 24)
    })
    var payload = Data()
    for i in 0..<24 {
        payload.append(block)
        payload.append(Data(repeating: UInt8(i), count: 1023))
    }
    let names = ["a.bin", "b.bin"]
    try payload.write(to: dir.appendingPathComponent(names[0]))
    payload.append(42)
    try payload.write(to: dir.appendingPathComponent(names[1]))
    for solid in [false, true] {
        let stem = solid ? "solid" : "normal"
        let flags = ["a", "-ma5", "-m3", "-md1m", "-hpVolumeTest", "-v32k", solid ? "-s" : "-s-"]
        let created = RarRunner.run(.rar, flags + ["--", stem + ".rar"] + names, cwd: dir.path)
        check(created.ok, "Create compressed RAR5 volumes")
        let volumes = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(stem + ".part") }.sorted { $0.path < $1.path }
        guard volumes.count >= 2, case .ok(var info) = RarRunner.list(volumes[0].path, password: "VolumeTest")
            else { throw CocoaError(.fileReadCorruptFile) }
        check(info.isSolid == solid && info.headersEncrypted && info.fileCount == 2, "List encrypted \(stem) volumes")
        let dest = dir.appendingPathComponent(stem)
        try fm.createDirectory(at: dest, withIntermediateDirectories: false)
        func stage(_ selection: [String]?) -> Stage {
            Ops.extractStages(info: info, names: selection, dest: dest.path, password: "VolumeTest", mode: .overwrite)[0]
        }
        check(stage(nil).tool == .unrar, "Unwatched volume uses standard reader")
        info.volumeWatch = try VolumeWatch(volumes[0], files: volumes, cancellation: TaskCancellation())
        check(stage(names).tool == .unrar, "Selections stay on standard reader")
        let full = stage(nil)
        check(full.tool == (EnergyPolicy.decodeWorkers > 1 ? .acceleratedUnrar : .unrar), "Honor power limits")
        let args = ["x", "-mt4", "-o+", "-y", "-pVolumeTest", "--", volumes[0].path, dest.path + "/"]
        check(RarRunner.run(.acceleratedUnrar, args).ok, "Decode \(stem) volumes")
        for name in names {
            check(try Data(contentsOf: dest.appendingPathComponent(name)) == Data(contentsOf: dir.appendingPathComponent(name)),
                  "Decoded \(stem) content matches \(name)")
        }
        var bad = args
        bad[4] = "-pIncorrect"
        check(!RarRunner.run(.acceleratedUnrar, bad).ok, "Reject wrong password")
        var bytes = try Data(contentsOf: volumes[1])
        bytes[bytes.count / 2] ^= 1
        try bytes.write(to: volumes[1])
        check(!RarRunner.run(.acceleratedUnrar, args).ok, "Reject damaged later volume")
        try fm.removeItem(at: volumes[1])
        check(!RarRunner.run(.acceleratedUnrar, args).ok, "Reject missing later volume")
    }
    let stage = dir.appendingPathComponent("private")
    let target = dir.appendingPathComponent("existing")
    try fm.createDirectory(at: stage, withIntermediateDirectories: false)
    try fm.createDirectory(at: target, withIntermediateDirectories: false)
    check(rejects { try ArchiveSafety.publishNewFolder(stage, to: target, token: TaskCancellation()) },
          "Do not replace even an empty folder created during extraction")
    let token = TaskCancellation()
    token.cancel()
    try fm.removeItem(at: target)
    check(rejects { try ArchiveSafety.publishNewFolder(stage, to: target, token: token) },
          "Cancelled publication leaves the destination absent")
    try ArchiveSafety.publishNewFolder(stage, to: target, token: TaskCancellation())
    check(fm.fileExists(atPath: target.path) && !fm.fileExists(atPath: stage.path), "Publish new folder exclusively")
}
