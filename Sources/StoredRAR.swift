import Foundation
import CommonCrypto
import CryptoKit
import Darwin
import zlib

/// Narrow RAR 5 store reader. UnRAR supplies the independent listing, and
/// handles unsupported formats. See https://www.rarlab.com/technote.htm.
final class StoredRAR {
    // Only recognize the fixed RAR5 encryption header supported below.
    // This is a prompt hint, never a substitute for UnRAR's actual listing.
    static func needsHeaderPassword(_ prefix: Data) -> Bool {
        guard prefix.count == 46, prefix.starts(with: [82, 97, 114, 33, 26, 7, 1, 0]),
              prefix.dropFirst(12).starts(with: [33, 4, 0, 0, 1]) else { return false }
        return prefix.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: UInt8.self).baseAddress!
            let expected = raw.loadUnaligned(fromByteOffset: 8, as: UInt32.self).littleEndian
            return crc32(0, ptr + 12, 34) == expected
        }
    }

    enum Failure: LocalizedError {
        case unsupported, invalid, io
        var errorDescription: String? {
            switch self {
            case .unsupported: return P("Desteklenmeyen RAR biçimi.", "Unsupported RAR format.")
            case .invalid: return P("RAR veri doğrulaması başarısız oldu.", "RAR data verification failed.")
            case .io: return P("RAR okunamadı veya çıktı yazılamadı. İzinleri ve boş alanı kontrol edin.",
                               "Cannot read the archive or write the output. Check permissions and free space.")
            }
        }
    }

    private struct Cursor {
        let bytes: [UInt8]
        var offset = 0
        var remaining: Int { bytes.count - offset }
        mutating func take(_ count: Int) throws -> [UInt8] {
            guard count >= 0, count <= remaining else { throw Failure.invalid }
            defer { offset += count }
            return Array(bytes[offset..<(offset + count)])
        }
        mutating func number() throws -> Int {
            var result = 0
            // Accept padded vints, never shift into the sign bit.
            for shift in stride(from: 0, through: 56, by: 7) {
                guard remaining > 0 else { throw Failure.invalid }
                let byte = bytes[offset]
                offset += 1
                result |= Int(byte & 127) << shift
                if byte < 128 { return result }
            }
            throw Failure.unsupported
        }
        mutating func word() throws -> UInt32 {
            let b = try take(4)
            return UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
        }
    }

    private final class Input {
        let fd: Int32
        let size: Int
        init(_ file: URL) throws {
            try ArchiveSafety.rejectLinks(in: file)
            let descriptor = open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard descriptor >= 0 else { throw Failure.io }
            var status = stat()
            guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG,
                  status.st_size >= 32, status.st_size < 1 << 44 else {
                close(descriptor)
                throw Failure.unsupported
            }
            fd = descriptor
            size = Int(status.st_size)
        }
        deinit { close(fd) }

        func read(_ offset: Int, _ length: Int, into buffer: UnsafeMutableRawPointer) throws {
            guard offset >= 0, length >= 0, length <= size - offset else { throw Failure.invalid }
            var received = 0
            while received < length {
                let n = pread(fd, buffer.advanced(by: received), length - received, off_t(offset + received))
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw Failure.io }
                received += n
            }
        }
        func bytes(_ offset: Int, _ length: Int) throws -> [UInt8] {
            var buffer = [UInt8](repeating: 0, count: length)
            try read(offset, length, into: &buffer)
            return buffer
        }
    }

    /// Only the standard shared-salt, plain CRC profile is supported. Check
    /// the supplied password against the complete RAR password-check field.
    private struct Cipher {
        let parameters: [UInt8]
        let check: [UInt8]
        let key: [UInt8]

        init(parameters: [UInt8], check: [UInt8], password: String) throws {
            guard parameters.count == 17, parameters[0] <= 18, check.count == 12,
                  !password.isEmpty, !password.utf8.contains(0), password.utf8.count <= 127 else { throw Failure.unsupported }
            let salt = Array(parameters.dropFirst())
            let rounds = UInt32(1) << parameters[0]
            func derive(_ count: UInt32) throws -> [UInt8] {
                var bytes = [UInt8](repeating: 0, count: 32)
                guard CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
                    salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), count, &bytes, 32) == kCCSuccess
                else { throw Failure.io }
                return bytes
            }
            var expected = [UInt8](repeating: 0, count: 8)
            for (i, byte) in try derive(rounds + 32).enumerated() { expected[i % 8] ^= byte }
            expected += SHA256.hash(data: Data(expected)).prefix(4)
            var difference: UInt8 = 0
            for i in 0..<12 { difference |= expected[i] ^ check[i] }
            guard difference == 0 else { throw Failure.invalid }
            self.parameters = parameters
            self.check = check
            key = try derive(rounds)
        }

        func decrypt(_ input: UnsafeRawPointer, _ count: Int, iv: UnsafeRawPointer,
                     into output: UnsafeMutableRawPointer) throws {
            var written = 0
            guard CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), 0, key, key.count,
                          iv, input, count, output, count, &written) == kCCSuccess,
                  written == count else { throw Failure.invalid }
        }
    }

    private struct Header {
        let type, flags, packed: Int
        var body: Cursor
        var extra: Cursor
    }

    private struct Fragment {
        let source: Input
        let start, length: Int
        let checksum: UInt32
    }
    private struct Item {
        let name: String
        let directory: Bool
        let size: Int
        let time: timespec
        let iv: [UInt8]
        var parts: [Fragment]
    }
    private var cipher: Cipher?
    private var items: [Item] = []

    private func header(_ input: Input, _ position: inout Int, encrypted: Bool) throws -> Header {
        let iv = encrypted ? try input.bytes(position, 16) : []
        position += iv.count
        func decode(_ count: Int) throws -> [UInt8] {
            let bytes = try input.bytes(position, count)
            guard encrypted else { return bytes }
            guard let cipher else { throw Failure.invalid }
            var output = [UInt8](repeating: 0, count: count)
            try cipher.decrypt(bytes, count, iv: iv, into: &output)
            return output
        }
        guard input.size - position >= 5 else { throw Failure.invalid }
        var prefix = Cursor(bytes: try decode(encrypted ? 16 : min(16, input.size - position)))
        let expected = try prefix.word()
        let size = try prefix.number()
        guard prefix.offset <= 7, size <= 65536 else { throw Failure.unsupported }
        let end = prefix.offset + size
        let length = encrypted ? (end + 15) & ~15 : end
        let data = try decode(length)
        position += length
        let crc = data.withUnsafeBufferPointer { crc32(0, $0.baseAddress! + 4, UInt32(end - 4)) }
        guard crc == expected else { throw Failure.invalid }
        var body = Cursor(bytes: Array(data[prefix.offset..<end]))
        let type = try body.number(), flags = try body.number()
        let extra = flags & 1 != 0 ? try body.number() : 0
        let packed = flags & 2 != 0 ? try body.number() : 0
        guard packed <= input.size - position, extra <= body.remaining else { throw Failure.invalid }
        return Header(type: type, flags: flags, packed: packed,
                      body: Cursor(bytes: try body.take(body.remaining - extra)), extra: Cursor(bytes: try body.take(extra)))
    }

    /// Parse every volume and reconcile every path before creating output.
    init(info: ArchiveInfo, files: [URL], password: String?, token: TaskCancellation) throws {
        guard info.kind == .rar, !info.isSolid, info.details.hasPrefix("RAR 5"),
              (2...32).contains(files.count), (1...4096).contains(info.entries.count) else { throw Failure.unsupported }
        try ArchiveSafety.validateEntries(info.entries)
        let ordered = files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var pending: Item?
        for (index, url) in ordered.enumerated() {
            try token.check()
            let input = try Input(url)
            guard try input.bytes(0, 8) == [82, 97, 114, 33, 26, 7, 1, 0] else { throw Failure.unsupported }
            var pos = 8
            if info.headersEncrypted {
                var crypt = try header(input, &pos, encrypted: false)
                guard crypt.type == 4, crypt.flags == 0, try crypt.body.number() == 0,
                      try crypt.body.number() == 1, crypt.body.remaining == 29, let password else { throw Failure.unsupported }
                let params = try crypt.body.take(17), check = try crypt.body.take(12)
                if let cipher {
                    guard cipher.parameters == params, cipher.check == check else { throw Failure.unsupported }
                } else { cipher = try Cipher(parameters: params, check: check, password: password) }
            }
            var main = try header(input, &pos, encrypted: info.headersEncrypted)
            guard main.type == 1, [0, 1, 4, 5].contains(main.flags), try main.body.number() == (index == 0 ? 1 : 3),
                  try index == 0 || main.body.number() == index, main.body.remaining == 0 else { throw Failure.unsupported }
            var first = true, split = false, quickOpen = false
            while true {
                try token.check()
                var h = try header(input, &pos, encrypted: info.headersEncrypted)
                let start = pos
                pos += h.packed
                if h.type == 5 {
                    guard !first, h.flags == 4, try h.body.number() == (index + 1 < files.count ? 1 : 0),
                          h.body.remaining == 0 else { throw Failure.invalid }
                    break
                }
                if h.type == 3 {
                    // The optional quick-open cache is never used as file data.
                    guard !quickOpen, h.flags == 7, try h.body.number() == 0 else { throw Failure.unsupported }
                    _ = try h.body.number()
                    guard try h.body.number() == 0, try h.body.number() == 0, try h.body.number() == 1,
                          try h.body.number() == 2, try h.body.take(2) == [81, 79], h.body.remaining == 0 else { throw Failure.unsupported }
                    quickOpen = true
                    continue
                }
                guard h.type == 2, !quickOpen, !split, (h.flags & ~24) == 3, h.extra.remaining >= 11,
                      items.count < info.entries.count else { throw Failure.unsupported }
                let previous = h.flags & 8 != 0
                split = h.flags & 16 != 0
                guard previous == (pending != nil), !previous || (first && h.packed > 0) else { throw Failure.invalid }
                first = false
                let flags = try h.body.number(), directory = flags == 1
                let size = try h.body.number(), attributes = try h.body.number()
                guard flags == 4 || directory, size <= 1 << 40,
                      attributes == (directory ? 0o40755 : 0o100644) else { throw Failure.unsupported }
                let checksum = directory ? 0 : try h.body.word()
                guard try h.body.number() == 0, try h.body.number() == 1 else { throw Failure.unsupported }
                let count = try h.body.number()
                let name = try h.body.take(count)
                let entry = info.entries[items.count]
                guard h.body.remaining == 0, name.elementsEqual(entry.name.utf8), entry.isDirectory == directory,
                      entry.size == size, entry.name == ArchiveSafety.relativePath(entry.name),
                      !entry.name.contains("\\"), entry.encrypted == (!directory && cipher != nil) else { throw Failure.unsupported }
                var iv: [UInt8] = []
                if let cipher, !directory {
                    guard h.extra.remaining >= 60, try h.extra.number() == 48, try h.extra.number() == 1,
                          try h.extra.number() == 0, try h.extra.number() == 1,
                          try h.extra.take(17) == cipher.parameters else { throw Failure.unsupported }
                    iv = try h.extra.take(16)
                    guard try h.extra.take(12) == cipher.check, h.packed % 16 == 0 else { throw Failure.invalid }
                }
                guard try h.extra.number() == 10, try h.extra.number() == 3, try h.extra.number() == 19,
                      h.extra.remaining == 8 else { throw Failure.unsupported }
                let time = timespec(tv_sec: Int(try h.extra.word()), tv_nsec: Int(try h.extra.word()))
                guard time.tv_nsec < 1_000_000_000, !directory || (!previous && !split && size == 0 && h.packed == 0),
                      !split || h.packed > 0 else { throw Failure.invalid }
                var item = pending ?? Item(name: entry.name, directory: directory, size: size, time: time, iv: iv, parts: [])
                guard item.iv == iv, item.time.tv_sec == time.tv_sec, item.time.tv_nsec == time.tv_nsec else { throw Failure.invalid }
                item.parts.append(Fragment(source: input, start: start, length: h.packed, checksum: checksum))
                if split { pending = item; continue }
                let bytes = item.parts.reduce(0) { $0 + $1.length }
                guard bytes == (iv.isEmpty ? size : (size + 15) & ~15), bytes == entry.packedSize,
                      directory || UInt32(entry.crc, radix: 16) == checksum else { throw Failure.invalid }
                items.append(item)
                pending = nil
            }
        }
        guard pending == nil, items.count == info.entries.count else { throw Failure.invalid }
    }

    /// The caller owns the private staging tree and discards it on any error.
    /// Each component is opened relative to a pinned directory, never a link.
    func extract(to staging: URL, workers: Int, token: TaskCancellation, progress: (String, Double) -> Void) throws {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        let root = open(staging.path, flags)
        guard root >= 0 else { throw Failure.io }
        defer { close(root) }
        let total = max(1, items.reduce(0) { $0 + $1.size })
        var completed = 0
        let directories = items.filter(\.directory).sorted { $0.name.utf8.count > $1.name.utf8.count }
        for item in items.filter({ !$0.directory }) + directories {
            try token.check()
            let components = item.name.split(separator: "/")
            guard let leaf = components.last else { throw Failure.invalid }
            var parent = root
            defer { if parent != root { close(parent) } }
            for part in components.dropLast(item.directory ? 0 : 1) {
                let name = String(part)
                guard mkdirat(parent, name, 0o755) == 0 || errno == EEXIST else { throw Failure.io }
                let next = openat(parent, name, flags)
                guard next >= 0 else { throw Failure.io }
                if parent != root { close(parent) }
                parent = next
            }
            var times = [item.time, item.time]
            if item.directory {
                guard futimens(parent, &times) == 0 else { throw Failure.io }
                continue
            }
            let fd = openat(parent, String(leaf), O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC | O_WRONLY, 0o644)
            guard fd >= 0 else { throw Failure.io }
            do {
                try write(item, fd: fd, workers: workers, token: token) { bytes in
                    progress(item.name, Double(completed + bytes) / Double(total))
                }
                guard futimens(fd, &times) == 0 else { throw Failure.io }
            } catch { close(fd); throw error }
            guard close(fd) == 0 else { throw Failure.io }
            completed += item.size
        }
    }

    private final class Block {
        let input: UnsafeMutablePointer<UInt8>
        let output: UnsafeMutablePointer<UInt8>
        let ready = DispatchGroup()
        var bytes = 0
        var packed: UInt = 0
        var plain: UInt = 0
        var error: Error?

        init(_ size: Int) {
            input = .allocate(capacity: size + 16)
            output = .allocate(capacity: size)
        }
        deinit { input.deallocate(); output.deallocate() }
    }

    /// Reuse a small ring of buffers. Each serial queue reads and decodes
    /// independently. Only the caller combines the CRCs and writes in order.
    private func write(_ item: Item, fd: Int32, workers: Int, token: TaskCancellation,
                       progress: (Int) -> Void) throws {
        let block = min(128 * 1024, max(16, (item.size + 15) & ~15))
        let width = min(max(workers, 1), 2, max(1, (item.size + block - 1) / block))
        let zeros = [UInt8](repeating: 0, count: block)
        let readers = (0..<width).map { DispatchQueue(label: "MacRARPlus.stored-reader.\($0)", qos: .userInitiated) }
        let ring = (0..<(item.size > block ? width * 3 : 1)).map { _ in Block(block) }
        defer { for chunk in ring { chunk.ready.wait() } }
        var offset = 0, digest: UInt = 0, last = 0
        var iv = item.iv
        for (index, part) in item.parts.enumerated() {
            let final = index == item.parts.count - 1
            let chunks = (part.length + block - 1) / block
            var packed: UInt = 0
            let start = offset
            for step in 0..<(chunks + ring.count) {
                try token.check()
                let chunk = ring[step % ring.count]
                if step >= ring.count {
                    chunk.ready.wait()
                    if let error = chunk.error { throw error }
                    if !final { packed = crc32_combine(packed, chunk.packed, chunk.bytes) }
                    digest = crc32_combine(digest, chunk.plain, chunk.bytes)
                    if memcmp(chunk.output, zeros, chunk.bytes) != 0 {
                        var sent = 0
                        while sent < chunk.bytes {
                            let n = pwrite(fd, chunk.output + sent, chunk.bytes - sent, off_t(offset + sent))
                            if n < 0 && errno == EINTR { continue }
                            guard n > 0 else { throw Failure.io }
                            sent += n
                        }
                    }
                    offset += chunk.bytes
                    if offset - last >= max(1 << 20, item.size / 100) {
                        last = offset
                        progress(offset)
                    }
                }
                guard step < chunks else { continue }
                readers[step % width].async(group: chunk.ready) { [cipher, iv] in
                    do {
                        try token.check()
                        let local = step * block
                        let length = min(block, part.length - local)
                        let valid = min(length, item.size - start - local)
                        guard valid > 0 else { throw Failure.invalid }
                        // In CBC, the preceding ciphertext block supplies the
                        // IV at an aligned boundary, including volume splits.
                        if let cipher {
                            let prefix = local > 0 ? 16 : 0
                            try part.source.read(part.start + local - prefix, length + prefix, into: chunk.input)
                            let data = chunk.input + prefix
                            if !final { chunk.packed = crc32(0, data, UInt32(length)) }
                            if local == 0 { try cipher.decrypt(data, length, iv: iv, into: chunk.output) }
                            else { try cipher.decrypt(data, length, iv: chunk.input, into: chunk.output) }
                        } else {
                            try part.source.read(part.start + local, length, into: chunk.output)
                        }
                        chunk.bytes = valid
                        chunk.plain = crc32(0, chunk.output, UInt32(valid))
                        if cipher == nil { chunk.packed = chunk.plain }
                    } catch { chunk.error = error }
                }
            }
            guard (final ? digest : packed) == part.checksum else { throw Failure.invalid }
            if cipher != nil && !final { iv = try part.source.bytes(part.start + part.length - 16, 16) }
        }
        try token.check()
        guard offset == item.size, ftruncate(fd, off_t(item.size)) == 0 else { throw Failure.io }
    }
}
