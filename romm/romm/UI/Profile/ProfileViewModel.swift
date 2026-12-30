//
//  ProfileViewModel.swift
//  romm
//
//  Created by Ilyas Hallak on 08.08.25.
//

import Foundation
import os
import Observation

@Observable
@MainActor
class ProfileViewModel {
    private let logger = Logger.viewModel
    private let getLocalDataSummaryUseCase: PGetLocalDataSummaryUseCase
    private let deleteLocalGameDataUseCase: PDeleteLocalGameDataUseCase
    private let webPlayerData: PWebPlayerDataRepository
    private let clearSetupConfigurationUseCase: PClearSetupConfigurationUseCase
    private let getGroupRomsUseCase: PGetGroupRomsUseCase
    private let saveGroupRomsUseCase: PSaveGroupRomsUseCase
    private let getServerConnectionUseCase: PGetServerConnectionUseCase
    private let downloads: PDownloadCancelling
    private let notificationCenter: NotificationCenter

    private(set) var serverConnection: ServerConnection?

    /// Shown in the logout confirmation, nil when it could not be read.
    private(set) var logoutSummary: LocalDataSummary?
    var isLogoutConfirmationPresented = false

    var groupRomsByMetaId: Bool {
        didSet {
            guard oldValue != groupRomsByMetaId else { return }
            saveGroupRomsUseCase.execute(groupRomsByMetaId)
        }
    }

    init(
        factory: PDependencyFactory = DefaultDependencyFactory.shared,
        downloads: PDownloadCancelling = DownloadQueueManager.shared,
        notificationCenter: NotificationCenter = .default
    ) {
        self.downloads = downloads
        self.notificationCenter = notificationCenter
        self.getLocalDataSummaryUseCase = factory.makeGetLocalDataSummaryUseCase()
        self.deleteLocalGameDataUseCase = factory.makeDeleteLocalGameDataUseCase()
        self.webPlayerData = factory.makeWebPlayerDataRepository()
        self.clearSetupConfigurationUseCase = factory.makeClearSetupConfigurationUseCase()
        self.getGroupRomsUseCase = factory.makeGetGroupRomsUseCase()
        self.saveGroupRomsUseCase = factory.makeSaveGroupRomsUseCase()
        self.getServerConnectionUseCase = factory.makeGetServerConnectionUseCase()
        self.groupRomsByMetaId = getGroupRomsUseCase.execute()
    }

    func refreshServerConnection() {
        serverConnection = getServerConnectionUseCase.execute()
    }
    
    /// Reads what is stored locally, then asks how to log out.
    func prepareLogout() async {
        let useCase = getLocalDataSummaryUseCase
        do {
            logoutSummary = try await Task.detached(priority: .userInitiated) { try useCase.execute() }.value
            logoutSummary?.hasWebPlayerData = await webPlayerData.hasData()
        } catch {
            logger.error("Reading local data for logout failed: \(error)")
            logoutSummary = nil
        }
        isLogoutConfirmationPresented = true
    }

    /// There is no server session to end: every request carries its own
    /// credentials, so logging out means forgetting them on this device.
    /// Running downloads stop either way, or they would finish after the
    /// account is gone.
    func logout(deletingData: Bool) async {
        logger.info("Logging out (deleting local data: \(deletingData))...")
        downloads.cancelAll()
        var notice: String?
        if deletingData {
            await webPlayerData.deleteAll()
            let useCase = deleteLocalGameDataUseCase
            do {
                try await Task.detached(priority: .userInitiated) { try useCase.execute() }.value
            } catch {
                logger.error("Deleting downloads on logout failed: \(error)")
                notice = String(localized: "Some downloads or saves could not be deleted.")
            }
        }
        restartSetup(notice: notice)
    }

    var logoutMessage: String { Self.logoutMessage(for: logoutSummary) }

    static func logoutMessage(for summary: LocalDataSummary?) -> String {
        guard let summary else {
            return "You will be signed out and returned to the setup screen."
        }
        guard summary.hasAnythingToDelete else { return "No ROMs or saves are on this device." }
        return deletionWarning(for: summary)
            + contents(of: summary)
            + (summary.hasDownloads
                ? "Deleting downloads also removes all saves and save states on this device"
                : "Deleting saves removes all saves and save states on this device")
            + (summary.hasSavesOfOthers ? ", including those from other servers and accounts." : ".")
            + (summary.hasWebPlayerData
                ? " This includes any saves the web player has not uploaded yet, which can't be counted here."
                : "")
    }

    private static func contents(of summary: LocalDataSummary) -> String {
        guard summary.hasDownloads else {
            return "No ROMs are downloaded, but there "
                + (summary.hasSaves ? "are saves on this device. " : "may be saves from the web player on this device. ")
        }
        let size = ByteCountFormatter.string(fromByteCount: summary.downloadedBytes, countStyle: .file)
        let roms = summary.downloadedROMCount == 1 ? "1 ROM" : "\(summary.downloadedROMCount) ROMs"
        return "You have \(roms) (\(size)) downloaded on this device. "
    }

    /// Comes first, so it is read before anything else in the alert.
    private static func deletionWarning(for summary: LocalDataSummary) -> String {
        guard summary.gamesWithUnsyncedSaves > 0 else { return "" }
        let data = summary.hasDownloads ? "downloads" : "saves"
        return "⚠️ \(unsyncedSaves(summary)) Deleting \(data) deletes them for good.\n\n"
    }

    private static func unsyncedSaves(_ summary: LocalDataSummary) -> String {
        let games = summary.gamesWithUnsyncedSaves
        let text = (games == 1 ? "1 game has" : "\(games) games have") + " saves that may not be on the server"
        switch summary.unsyncedGamesOfOthers {
        case 0: return text + "."
        case games: return text + ", from another server or account."
        case let others: return text + ", \(others) of them from another server or account."
        }
    }

    /// `notice` is shown once the setup screen is back.
    func restartSetup(notice: String? = nil) {
        logger.info("Restarting setup...")

        do {
            try clearSetupConfigurationUseCase.execute()
            logger.info("Setup restart complete")

            // Notify AppViewModel to transition to setup state
            notificationCenter.post(
                name: .restartSetupRequested,
                object: nil,
                userInfo: notice.map { [RestartSetupNotice.userInfoKey: $0] }
            )
        } catch {
            logger.error("Failed to restart setup: \(error)")
        }
    }
}

// MARK: - Notification Names
extension NSNotification.Name {
    static let restartSetupRequested = NSNotification.Name("RestartSetupRequested")
    static let sessionExpired = NSNotification.Name("SessionExpired")
}

enum RestartSetupNotice {
    static let userInfoKey = "notice"
}
