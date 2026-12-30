import Foundation

final class CloudSaveSyncSettings: ObservableObject, PCloudSaveSyncStore, PCloudSaveSyncSettings, PSaveSyncOutcomeStore {
    static let shared = CloudSaveSyncSettings()

    private let userDefaults = UserDefaults.standard
    private let serverData: PServerDataScope = ServerDataRepository.shared
    private enum Keys {
        static let enabled = "cloud_save_sync_enabled"
        static let lastSyncDatePrefix = "cloud_save_sync_last_date_"
        static let lastSyncTriggerPrefix = "cloud_save_sync_last_trigger_"
        static let lastRunDate = "cloud_save_sync_last_run_date"
        static let lastRunUploaded = "cloud_save_sync_last_run_uploaded"
        static let lastRunDownloaded = "cloud_save_sync_last_run_downloaded"
        static let lastRunConflicts = "cloud_save_sync_last_run_conflicts"
        static let lastRunFailed = "cloud_save_sync_last_run_failed"
        static let lastRunFailureReason = "cloud_save_sync_last_run_failure_reason"
    }

    @Published var isEnabled: Bool {
        didSet { userDefaults.set(isEnabled, forKey: Keys.enabled) }
    }

    private init() {
        self.isEnabled = userDefaults.bool(forKey: Keys.enabled)
    }

    // MARK: - Per-ROM sync metadata

    /// Persists the most recent sync for a ROM so the UI can show when and how
    /// it last happened. Called both by the automatic session sync and the
    /// manual sync sheet.
    func recordSync(romId: Int, trigger: SyncTrigger, date: Date = Date()) {
        userDefaults.set(date.timeIntervalSince1970, forKey: Keys.lastSyncDatePrefix + serverData.key(for: romId).path)
        userDefaults.set(trigger.rawValue, forKey: Keys.lastSyncTriggerPrefix + serverData.key(for: romId).path)
    }

    func lastSync(romId: Int) -> SyncMetadata? {
        let dateKey = Keys.lastSyncDatePrefix + serverData.key(for: romId).path
        guard userDefaults.object(forKey: dateKey) != nil else { return nil }
        let timestamp = userDefaults.double(forKey: dateKey)
        guard timestamp > 0 else { return nil }
        let trigger = SyncTrigger(rawValue: userDefaults.string(forKey: Keys.lastSyncTriggerPrefix + serverData.key(for: romId).path) ?? "") ?? .automatic
        return SyncMetadata(date: Date(timeIntervalSince1970: timestamp), trigger: trigger)
    }

    // MARK: - Last run

    func recordRun(_ outcome: SaveSyncOutcome) {
        userDefaults.set(outcome.date.timeIntervalSince1970, forKey: accountKey(Keys.lastRunDate))
        userDefaults.set(outcome.uploaded, forKey: accountKey(Keys.lastRunUploaded))
        userDefaults.set(outcome.downloaded, forKey: accountKey(Keys.lastRunDownloaded))
        userDefaults.set(outcome.conflicts, forKey: accountKey(Keys.lastRunConflicts))
        userDefaults.set(outcome.failed, forKey: accountKey(Keys.lastRunFailed))
        userDefaults.set(outcome.failureReason, forKey: accountKey(Keys.lastRunFailureReason))
    }

    /// The badge must not show the last run of someone else.
    private func accountKey(_ key: String) -> String {
        serverData.currentAccountId.map { "\(key).\($0)" } ?? key
    }

    func lastRun() -> SaveSyncOutcome? {
        // Checked for presence rather than for a non-zero date: a run is only
        // absent when nothing ever wrote one, and "no run yet" must not be
        // confused with a run that found nothing to do.
        guard userDefaults.object(forKey: accountKey(Keys.lastRunDate)) != nil else { return nil }
        return SaveSyncOutcome(
            date: Date(timeIntervalSince1970: userDefaults.double(forKey: accountKey(Keys.lastRunDate))),
            uploaded: userDefaults.integer(forKey: accountKey(Keys.lastRunUploaded)),
            downloaded: userDefaults.integer(forKey: accountKey(Keys.lastRunDownloaded)),
            conflicts: userDefaults.integer(forKey: accountKey(Keys.lastRunConflicts)),
            failed: userDefaults.integer(forKey: accountKey(Keys.lastRunFailed)),
            failureReason: userDefaults.string(forKey: accountKey(Keys.lastRunFailureReason))
        )
    }
}
