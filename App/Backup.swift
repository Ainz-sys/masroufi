import Foundation
import WidgetKit
import CryptoKit
import CommonCrypto
import Security

// MARK: - Encryption

/// Backups are sealed with AES-256-GCM under a key made from the person's backup password
/// (PBKDF2-HMAC-SHA256, a fresh random salt for every file). Without the password a backup is unreadable,
/// wherever the file ends up: iCloud Drive, a shared copy, another phone.
enum BackupCrypto {
    static let magic = Data("MSRF".utf8) + Data([1])          // "MSRF", format 1
    static let rounds: UInt32 = 310_000

    static func isSealed(_ data: Data) -> Bool { data.starts(with: magic) }

    static func key(_ password: String, salt: Data, rounds: UInt32) -> SymmetricKey? {
        let pw = password.precomposedStringWithCanonicalMapping
        var out = [UInt8](repeating: 0, count: 32)
        let outLen = out.count
        let status = salt.withUnsafeBytes { s -> Int32 in
            pw.withCString { p in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p, pw.utf8.count,
                                     s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, outLen)
            }
        }
        return status == Int32(kCCSuccess) ? SymmetricKey(data: out) : nil
    }

    static func seal(_ plain: Data, password: String) -> Data? {
        var salt = Data(count: 16)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) } == errSecSuccess
        guard ok, let k = key(password, salt: salt, rounds: rounds),
              let box = try? AES.GCM.seal(plain, using: k), let combined = box.combined else { return nil }
        var out = magic
        out.append(salt)
        out.append(contentsOf: withUnsafeBytes(of: rounds.bigEndian) { Array($0) })
        out.append(combined)
        return out
    }

    /// nil when the password is wrong or the file was changed.
    static func open(_ sealed: Data, password: String) -> Data? {
        let d = Data(sealed)        // indices from 0
        let head = magic.count
        guard isSealed(d), d.count > head + 16 + 4 + 12 + 16 else { return nil }
        let salt = d.subdata(in: head..<(head + 16))
        let r = d.subdata(in: (head + 16)..<(head + 20)).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard (10_000...5_000_000).contains(r),                       // a crafted file can't make the phone hang
              let k = key(password, salt: salt, rounds: r),
              let box = try? AES.GCM.SealedBox(combined: d.subdata(in: (head + 20)..<d.count)) else { return nil }
        return try? AES.GCM.open(box, using: k)
    }
}

/// The backup password, in the iPhone's Keychain (synced by iCloud Keychain when it's on, end-to-end encrypted).
enum BackupKeychain {
    static let service = "com.masroufi.backup"
    static let account = "password"

    static func get() -> String? {
        if Demo.active { return Demo.screen?.hasPrefix("backup") == true ? "demo-password" : nil }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static var isSet: Bool { BackupKeychain.get() != nil }

    @discardableResult
    static func set(_ password: String) -> Bool {
        guard !Demo.active else { return true }
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account, kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
        SecItemDelete(base as CFDictionary)
        let value = Data(password.utf8)
        for sync in [true, false] {   // iCloud Keychain when available, else this iPhone only
            let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                      kSecAttrAccount as String: account, kSecValueData as String: value,
                                      kSecAttrSynchronizable as String: sync,
                                      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
            if SecItemAdd(add as CFDictionary, nil) == errSecSuccess { return true }
        }
        return false
    }
}

// MARK: - Files

/// Copies of all the data, encrypted: in the app's folder in Files (On My iPhone › Masroufi › Backups),
/// and, when the person picks one, in a folder of their own such as iCloud Drive.
enum Backup {
    static let prefix = "Masroufi-backup-"
    static let ext = "masroufi"
    static let keep = 12

    struct Entry: Identifiable, Hashable {
        var url: URL
        var date: Date
        var size: Int
        var note: String          // "" or "before-restore" / "before-delete"
        var count: Int?           // transactions, written in the file name
        var sealed: Bool          // encrypted (.masroufi) or an old plain copy (.json)
        var id: URL { url }
    }

    enum ReadResult { case ok(AppData), needsPassword, notBackup }

    static var dir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func encode(_ d: AppData) -> Data? {
        let e = JSONEncoder()
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try? e.encode(d)
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HHmmss"; return f
    }()

    static func fileName(_ now: Date, note: String = "", count: Int?) -> String {
        prefix + stamp.string(from: now) + (count.map { "-n\($0)" } ?? "") + (note.isEmpty ? "" : "-" + note) + "." + ext
    }

    /// Writes an encrypted backup and keeps only the newest few. Returns the file.
    @discardableResult
    static func write(_ d: AppData, now: Date = Date(), note: String = "", password: String) throws -> URL {
        guard let plain = encode(d), let sealed = BackupCrypto.seal(plain, password: password) else { throw CocoaError(.fileWriteUnknown) }
        let url = dir.appendingPathComponent(fileName(now, note: note, count: d.transactions.count))
        try sealed.write(to: url, options: [.atomic, .completeFileProtection])
        prune(dir)
        return url
    }

    static func list() -> [Entry] { list(in: dir) }

    static func list(in folder: URL) -> [Entry] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let urls = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix(prefix) && [ext, "json"].contains($0.pathExtension.lowercased()) }
            .map { u in
                let v = try? u.resourceValues(forKeys: Set(keys))
                let name = u.deletingPathExtension().lastPathComponent.dropFirst(prefix.count)
                let parts = name.split(separator: "-").map(String.init)
                let date = parts.count >= 4 ? stamp.date(from: parts.prefix(4).joined(separator: "-")) : nil
                var rest = Array(parts.dropFirst(4))
                var count: Int? = nil
                if let first = rest.first, first.hasPrefix("n"), let n = Int(first.dropFirst()) { count = n; rest.removeFirst() }
                return Entry(url: u, date: date ?? v?.contentModificationDate ?? .distantPast, size: v?.fileSize ?? 0,
                             note: rest.joined(separator: "-"), count: count, sealed: u.pathExtension.lowercased() == ext)
            }
            .sorted { $0.date > $1.date }
    }

    static func prune(_ folder: URL) {
        for e in list(in: folder).dropFirst(keep) { try? FileManager.default.removeItem(at: e.url) }
    }

    private static func load(_ url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 200_000_000 { return nil }
        var raw: Data? = nil
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { u in raw = try? Data(contentsOf: u) }
        return raw ?? (try? Data(contentsOf: url))
    }

    private static func decode(_ data: Data) -> AppData? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["transactions"] != nil, obj["categories"] != nil else { return nil }
        return try? Persistence.decoder.decode(AppData.self, from: data)
    }

    /// Reads a backup file (from the app's folder, Files or iCloud Drive): encrypted ones with the password.
    static func read(_ url: URL, password: String?) -> ReadResult {
        guard let data = load(url), data.count < 200_000_000 else { return .notBackup }
        if BackupCrypto.isSealed(data) {
            guard let pw = password, let plain = BackupCrypto.open(data, password: pw) else { return .needsPassword }
            return decode(plain).map { .ok($0) } ?? .notBackup
        }
        return decode(data).map { .ok($0) } ?? .notBackup
    }

    /// Seals one file again under `new`: an old plain copy, or one sealed with `old`. Returns true when it was done.
    static func reseal(_ e: Entry, old: String?, new: String) -> Bool {
        guard let data = try? Data(contentsOf: e.url) else { return false }
        let plain: Data
        if BackupCrypto.isSealed(data) {
            guard let o = old, let p = BackupCrypto.open(data, password: o) else { return false }
            plain = p
        } else {
            guard decode(data) != nil else { return false }
            plain = data
        }
        guard let sealed = BackupCrypto.seal(plain, password: new) else { return false }
        let count = e.count ?? (try? JSONSerialization.jsonObject(with: plain) as? [String: Any])?["transactions"].flatMap { ($0 as? [Any])?.count }
        let target = e.url.deletingLastPathComponent().appendingPathComponent(fileName(e.date, note: e.note, count: count))
        var ok = false
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: nil) { u in
            ok = (try? sealed.write(to: u, options: [.atomic, .completeFileProtection])) != nil
        }
        if ok && target != e.url { try? FileManager.default.removeItem(at: e.url) }   // no plain copy left behind
        return ok
    }

    // MARK: A folder of the person's own (iCloud Drive)

    static func bookmark(for folder: URL) -> Data? {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Runs `body` inside the chosen folder; nil when it can't be reached. Also a fresh bookmark when the old one went stale.
    static func inFolder<T>(_ bookmark: Data, _ body: (URL) -> T) -> (T?, Data?) {
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return (nil, nil) }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let r = body(folder)
        let fresh = stale ? (try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) : nil
        return (r, fresh)
    }

    /// Copies a backup into the chosen folder.
    static func copy(_ file: URL, to bookmark: Data) -> (ok: Bool, fresh: Data?) {
        let (r, fresh) = inFolder(bookmark) { folder -> Bool in
            guard let data = try? Data(contentsOf: file) else { return false }
            let target = folder.appendingPathComponent(file.lastPathComponent)
            var ok = false
            NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: nil) { u in
                ok = (try? data.write(to: u, options: [.atomic])) != nil
            }
            if ok { prune(folder) }
            return ok
        }
        return (r ?? false, fresh)
    }
}

// MARK: - Store

extension Store {
    enum BackupOutcome { case saved(folder: Bool), noPassword, failed }

    /// Makes an encrypted backup now (and copies it to the chosen folder). Needs the backup password.
    @discardableResult
    func backupNow(note: String = "") -> BackupOutcome {
        guard !Demo.active else { return .saved(folder: true) }
        guard let pw = BackupKeychain.get() else { return .noPassword }
        let now = Date()
        guard let url = try? Backup.write(data, now: now, note: note, password: pw) else { return .failed }
        var folderOK = true
        var fresh: Data? = nil
        if let bm = data.backupFolder {
            let r = Backup.copy(url, to: bm)
            folderOK = r.ok; fresh = r.fresh
        }
        if note.isEmpty || fresh != nil {
            update { d in
                if note.isEmpty { d.lastBackup = now }
                if let f = fresh { d.backupFolder = f }
            }
        }
        return .saved(folder: folderOK)
    }

    /// Once a day, when the app opens.
    func autoBackupIfDue() {
        guard !Demo.active, data.autoBackup, !data.transactions.isEmpty else { return }
        if let last = data.lastBackup, Date().timeIntervalSince(last) < 20 * 3600 { return }
        backupNow()
    }

    /// Sets (or changes) the backup password and seals every backup already made with it, here and in the chosen
    /// folder, so no readable copy is left anywhere. Returns how many files were sealed, or nil if it couldn't be saved.
    func setBackupPassword(_ new: String) -> Int? {
        let old = BackupKeychain.get()
        guard BackupKeychain.set(new) else { return nil }
        var n = 0
        for e in Backup.list() where !(e.sealed && old == nil) { if Backup.reseal(e, old: old, new: new) { n += 1 } }
        if let bm = data.backupFolder {
            let (done, fresh) = Backup.inFolder(bm) { folder -> Int in
                Backup.list(in: folder).filter { !($0.sealed && old == nil) && Backup.reseal($0, old: old, new: new) }.count
            }
            n += done ?? 0
            if let f = fresh { update { $0.backupFolder = f } }
        }
        if !data.transactions.isEmpty { backupNow() }
        return n
    }

    func setBackupFolder(_ url: URL?) -> Bool {
        guard let url else { update { $0.backupFolder = nil; $0.backupFolderName = nil }; return true }
        guard let bm = Backup.bookmark(for: url) else { return false }
        update { $0.backupFolder = bm; $0.backupFolderName = url.lastPathComponent }
        // the newest encrypted backup goes there right away
        if let latest = Backup.list().first(where: \.sealed) { _ = Backup.copy(latest.url, to: bm) } else { backupNow() }
        return true
    }

    /// Replaces all the data with a backup. The current data is backed up first.
    func restore(_ backup: AppData) {
        guard !Demo.active else { return }
        backupNow(note: "before-restore")
        var r = backup
        // this iPhone's own backup choices stay
        r.backupFolder = data.backupFolder; r.backupFolderName = data.backupFolderName
        r.autoBackup = data.autoBackup; r.lastBackup = data.lastBackup
        r.rev = max(Persistence.load().rev, data.rev, backup.rev) + 1
        _ = Ledger.repair(&r)
        replaceAll(r)
    }
}
