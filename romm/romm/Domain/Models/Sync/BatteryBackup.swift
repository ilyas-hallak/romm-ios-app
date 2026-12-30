import Foundation

/// Which side a conflict-resolution backup came from, named into the file so
/// a later look in Files.app can tell them apart.
enum BatteryBackupOrigin: String {
    case local
    case server
}

/// A battery save set aside before something replaced it.
struct BatteryBackup: Identifiable, Equatable {
    let fileName: String
    let date: Date
    let origin: BatteryBackupOrigin
    let sizeBytes: Int

    var id: String { fileName }
}

/// Pure naming/pruning rules for the conflict-resolution backups kept under
/// `Saves/<romId>/backups/` (see `PSaveStore.backupBattery`), split out so
/// they can be tested without touching the filesystem.
enum BatteryBackupNaming {
    static let keepCount = 10

    static func fileName(at date: Date, origin: BatteryBackupOrigin) -> String {
        "battery-\(iso8601(date))-\(origin.rawValue).sav"
    }

    /// `nil` for a file that is not named like a backup.
    static func backup(fileName: String, sizeBytes: Int) -> BatteryBackup? {
        guard let match = fileName.wholeMatch(of: /battery-(.+)-([a-z]+)\.sav/),
              let date = formatter.date(from: String(match.1)),
              let origin = BatteryBackupOrigin(rawValue: String(match.2)) else { return nil }
        return BatteryBackup(fileName: fileName, date: date, origin: origin, sizeBytes: sizeBytes)
    }

    /// Which of the existing backup file names should be deleted to keep only
    /// the newest `keepCount`. ISO 8601 timestamps sort lexically the same as
    /// chronologically, so a plain string sort is enough to tell newest from
    /// oldest without parsing anything back out of the name.
    static func namesToPrune(existing: [String], keeping keepCount: Int = keepCount) -> [String] {
        guard existing.count > keepCount else { return [] }
        return Array(existing.sorted().prefix(existing.count - keepCount))
    }

    /// Fractional seconds so two backups taken within the same second (easy to
    /// hit when a backup happens programmatically rather than by hand) still
    /// get distinct, newest-first-sortable names instead of overwriting one
    /// another.
    private static func iso8601(_ date: Date) -> String { formatter.string(from: date) }

    private static var formatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}
