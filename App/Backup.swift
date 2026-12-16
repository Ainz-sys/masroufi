import Foundation
import WidgetKit

/// Copies of all the data as JSON files: in the app's folder in Files (On My iPhone › Masroufi › Backups),
/// and, when the person picks one, in a folder of their own such as iCloud Drive.
enum Backup {
    static let prefix = "Masroufi-backup-"
    static let keep = 12

    struct Entry: Identifiable, Hashable {
        var url: URL
        var date: Date
        var size: Int
        var note: String          // "" or "before-restore" / "before-delete"
        var id: URL { url }
    }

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

    static func fileName(_ now: Date, note: String = "") -> String {
        prefix + stamp.string(from: now) + (note.isEmpty ? "" : "-" + note) + ".json"
    }

    /// Writes a backup and keeps only the newest few. Returns the file.
    @discardableResult
    static func write(_ d: AppData, now: Date = Date(), note: String = "") throws -> URL {
        guard let data = encode(d) else { throw CocoaError(.fileWriteUnknown) }
        let url = dir.appendingPathComponent(fileName(now, note: note))
        try data.write(to: url, options: [.atomic])
        prune(dir)
        return url
    }

    static func list() -> [Entry] { list(in: dir) }

    static func list(in folder: URL) -> [Entry] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let urls = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension.lowercased() == "json" }
            .map { u in
                let v = try? u.resourceValues(forKeys: Set(keys))
                let name = u.deletingPathExtension().lastPathComponent.dropFirst(prefix.count)
                let parts = name.split(separator: "-")
                let date = parts.count >= 4 ? stamp.date(from: parts.prefix(4).joined(separator: "-")) : nil
                let note = parts.count > 4 ? parts.dropFirst(4).joined(separator: "-") : ""
                return Entry(url: u, date: date ?? v?.contentModificationDate ?? .distantPast, size: v?.fileSize ?? 0, note: note)
            }
            .sorted { $0.date > $1.date }
    }

    static func prune(_ folder: URL) {
        for e in list(in: folder).dropFirst(keep) { try? FileManager.default.removeItem(at: e.url) }
    }

    /// Reads a backup file (from the app's folder, Files or iCloud Drive). nil when it isn't Masroufi data.
    static func read(_ url: URL) -> AppData? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var raw: Data? = nil
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { u in raw = try? Data(contentsOf: u) }
        guard let data = raw ?? (try? Data(contentsOf: url)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["transactions"] != nil, obj["categories"] != nil,
              let d = try? Persistence.decoder.decode(AppData.self, from: data) else { return nil }
        return d
    }

    /// How many transactions a backup holds, read once per file.
    private static var counts: [URL: Int] = [:]
    static func count(_ e: Entry) -> Int? {
        if let n = counts[e.url] { return n }
        guard let data = try? Data(contentsOf: e.url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let txs = obj["transactions"] as? [Any] else { return nil }
        counts[e.url] = txs.count
        return txs.count
    }

    // MARK: A folder of the person's own (iCloud Drive)

    static func bookmark(for folder: URL) -> Data? {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Copies a backup into the chosen folder. Returns false when the folder can't be reached,
    /// and a fresh bookmark when the old one went stale.
    static func copy(_ file: URL, to bookmark: Data) -> (ok: Bool, fresh: Data?) {
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return (false, nil) }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: file) else { return (false, nil) }
        let target = folder.appendingPathComponent(file.lastPathComponent)
        var ok = false
        var err: NSError? = nil
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &err) { u in
            ok = (try? data.write(to: u, options: [.atomic])) != nil
        }
        if ok { prune(folder) }
        let fresh = stale ? (try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) : nil
        return (ok, fresh)
    }
}

extension Store {
    /// Makes a backup now (and copies it to the chosen folder): whether it was saved, and whether the folder got its copy.
    @discardableResult
    func backupNow(note: String = "") -> (saved: Bool, folder: Bool) {
        guard !Demo.active else { return (true, true) }
        let now = Date()
        guard let url = try? Backup.write(data, now: now, note: note) else { return (false, false) }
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
        return (true, folderOK)
    }

    /// Once a day, when the app opens.
    func autoBackupIfDue() {
        guard !Demo.active, data.autoBackup, !data.transactions.isEmpty else { return }
        if let last = data.lastBackup, Date().timeIntervalSince(last) < 20 * 3600 { return }
        backupNow()
    }

    func setBackupFolder(_ url: URL?) -> Bool {
        guard let url else { update { $0.backupFolder = nil; $0.backupFolderName = nil }; return true }
        guard let bm = Backup.bookmark(for: url) else { return false }
        update { $0.backupFolder = bm; $0.backupFolderName = url.lastPathComponent }
        // the newest backup goes there right away
        if let latest = Backup.list().first { _ = Backup.copy(latest.url, to: bm) } else { backupNow() }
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
