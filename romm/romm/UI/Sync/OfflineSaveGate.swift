import Foundation
import Observation
import SwiftUI

/// Asks the player what has to be settled before a game starts: whether to play
/// a web player game on this device while the server is gone, and which save to
/// keep when this device and the server have different ones.
@Observable
@MainActor
final class OfflineSaveGate {
    struct OfflineQuestion {
        let savedAt: Date?

        var message: String {
            let save = savedAt.map {
                String(localized: "This device's save from \($0.formatted(date: .abbreviated, time: .shortened)) is used.")
            } ?? String(localized: "There is no save on this device, so the game starts from the beginning.")
            return String(localized: "Your RomM server can't be reached, but this game can run on this device. \(save)")
                + "\n\n"
                + String(localized: "Save states are not available. Once the server is back, you choose which save to keep.")
        }
    }

    private struct OpenConflict {
        /// `nil` stands for the newest save the server has.
        let saveId: Int?
    }

    typealias MakeConflict = (_ romId: Int, _ saveId: Int?, _ onResolved: @escaping () async -> Void) -> BatteryConflictViewModel

    var offlineQuestion: OfflineQuestion?
    var conflict: BatteryConflictViewModel?

    private let saveStore: PSaveStore
    private let serverData: PServerDataScope
    private let syncSettings: PCloudSaveSyncSettings
    private let previewSync: (_ romId: Int) async throws -> SyncPreview
    private let isServerReachable: () async -> Bool
    private let makeConflict: MakeConflict
    private var answer: CheckedContinuation<Bool, Never>?
    private var maySheetStart = false

    init(
        saveStore: PSaveStore,
        serverData: PServerDataScope,
        syncSettings: PCloudSaveSyncSettings,
        previewSync: @escaping (_ romId: Int) async throws -> SyncPreview,
        isServerReachable: @escaping () async -> Bool,
        makeConflict: @escaping MakeConflict
    ) {
        self.saveStore = saveStore
        self.serverData = serverData
        self.syncSettings = syncSettings
        self.previewSync = previewSync
        self.isServerReachable = isServerReachable
        self.makeConflict = makeConflict
    }

    convenience init(factory: PDependencyFactory) {
        self.init(
            saveStore: factory.saveStore,
            serverData: factory.serverData,
            syncSettings: CloudSaveSyncSettings.shared,
            previewSync: { try await factory.makeSyncPreviewUseCase().execute(romIds: [$0]) },
            isServerReachable: { [apiClient = factory.apiClient] in await apiClient.isServerReachable() },
            makeConflict: { factory.makeBatteryConflictViewModel(romId: $0, saveId: $1, onResolved: $2) }
        )
    }

    /// False when the player backed out.
    func mayStart(_ decision: LaunchDecision, romId: Int) async -> Bool {
        #if !APP_STORE
        if case .offline = decision {
            let isBlank = BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: romId)
            offlineQuestion = OfflineQuestion(savedAt: isBlank ? nil : saveStore.batteryModifiedAt(romId: romId))
            guard await waitForAnswer() else { return false }
            // The emulator cannot be presented while the alert still closes.
            try? await Task.sleep(for: .milliseconds(400))
            return true
        }
        #endif
        guard let open = await openConflict(decision, romId: romId) else { return true }
        maySheetStart = false
        conflict = makeConflict(romId, open.saveId) { [weak self] in self?.maySheetStart = true }
        return await waitForAnswer()
    }

    func answerOffline(_ playsOffline: Bool) { finish(playsOffline) }

    /// Only a game on this device plays on with the local save, the web player
    /// has the server's.
    private func openConflict(_ decision: LaunchDecision, romId: Int) async -> OpenConflict? {
        let isUndecided = saveStore.isBatteryUndecided(romId: romId)
        guard isUndecided || (decision.runsOnThisDevice && syncSettings.isEnabled),
              serverData.canSync(romId: romId), await isServerReachable() else { return nil }
        if isUndecided { return OpenConflict(saveId: nil) }
        // A server that cannot tell leaves it to the sync at the start.
        guard let preview = try? await previewSync(romId) else { return nil }
        return preview.conflicts.first.map { OpenConflict(saveId: $0.saveId) }
    }

    func decideLater() {
        guard let conflict else { return }
        do {
            try saveStore.setBatteryUndecided(romId: conflict.romId, true)
        } catch {
            conflict.errorMessage = error.localizedDescription
            return
        }
        maySheetStart = true
        self.conflict = nil
    }

    func conflictSheetClosed() { finish(maySheetStart) }

    private func waitForAnswer() async -> Bool {
        // A second tap on Play must not leave the first one waiting forever.
        finish(false)
        return await withCheckedContinuation { answer = $0 }
    }

    private func finish(_ mayStart: Bool) {
        answer?.resume(returning: mayStart)
        answer = nil
    }
}

private struct OfflineSaveGateModifier: ViewModifier {
    @Bindable var gate: OfflineSaveGate
    let romName: String

    func body(content: Content) -> some View {
        content
            .alert(
                "Play Offline?",
                isPresented: Binding(get: { gate.offlineQuestion != nil }, set: { if !$0 { gate.offlineQuestion = nil } }),
                presenting: gate.offlineQuestion
            ) { _ in
                Button("Play Offline") { gate.answerOffline(true) }
                Button("Cancel", role: .cancel) { gate.answerOffline(false) }
            } message: { question in
                Text(question.message)
            }
            .sheet(item: $gate.conflict, onDismiss: gate.conflictSheetClosed) { conflict in
                BatteryConflictResolutionSheet(viewModel: conflict, romName: romName, onDecideLater: gate.decideLater)
            }
    }
}

extension View {
    func offlineSaveGate(_ gate: OfflineSaveGate, romName: String) -> some View {
        modifier(OfflineSaveGateModifier(gate: gate, romName: romName))
    }
}
