import Foundation

/// Страховочные копии перед необратимыми операциями (импорт с заменой,
/// первое включение синка) — в `Application Support/Thoughts/Backups`,
/// рядом с самим board.json. Хранятся последние `keepCount` и не дольше `retention`,
/// остальные удаляются (в том числе before-markdown-*.json от BoardStore).
///
/// Не шифруются: лежат в том же sandbox-контейнере, что и открытый
/// board.json, — пароль здесь ничего бы не добавил.
enum AutomaticBackups {
    private static let keepCount = 10
    private static let retention: TimeInterval = 30 * 24 * 3600

    static var folder: URL {
        BoardStore.dataFolder.appendingPathComponent("Backups", isDirectory: true)
    }

    /// - Parameter reason: короткий префикс имени файла, напр. "before-import".
    @discardableResult
    static func write(_ snapshot: BoardSnapshot, reason: String, now: Date = Date()) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let url = folder.appendingPathComponent("\(reason)-\(formatter.string(from: now)).\(BackupCodec.fileExtension)")

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try BackupCodec.encode(snapshot, password: nil, now: now).write(to: url, options: .atomic)
        } catch {
            print("Automatic backup failed: \(error)")
            return nil
        }
        pruneOldBackups()
        return url
    }

    static func pruneOldBackups(in folder: URL = folder, now: Date = Date()) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        for url in files where url.pathExtension == BackupCodec.fileExtension || url.lastPathComponent.hasPrefix("before-markdown-") {
            if now.timeIntervalSince(creationDate(url)) > retention { try? FileManager.default.removeItem(at: url) }
        }
        let backups = files
            .filter { $0.pathExtension == BackupCodec.fileExtension }
            .sorted { creationDate($0) > creationDate($1) }
        for url in backups.dropFirst(keepCount) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func creationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }
}
