import Foundation
import Observation
import SwiftUI

/// Asks the player what has to be settled before a game starts: whether to play
/// a web player game on this device while the server is gone, and afterwards
/// which of the two saves to keep.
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

    var offlineQuestion: OfflineQuestion?
    var conflict: BatteryConflictViewModel?

    private let saveStore: PSaveStore
    private let serverData: PServerDataScope
    private let isServerReachable: () async -> Bool
    private let makeConflict: (_ romId: Int, _ onResolved: @escaping () async -> Void) -> BatteryConflictViewModel
    private var answer: CheckedContinuation<Bool, Never>?
    private var maySheetStart = false

    init(factory: PDependencyFactory) {
        saveStore = factory.saveStore
        serverData = factory.serverData
        isServerReachable = { [apiClient = factory.apiClient] in await apiClient.isServerReachable() }
        makeConflict = { factory.makeBatteryConflictViewModel(romId: $0, saveId: nil, onResolved: $1) }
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
        guard saveStore.isBatteryUndecided(romId: romId), serverData.canSync(romId: romId),
              await isServerReachable() else { return true }
        maySheetStart = false
        conflict = makeConflict(romId) { [weak self] in self?.maySheetStart = true }
        return await waitForAnswer()
    }

    func answerOffline(_ playsOffline: Bool) { finish(playsOffline) }

    func decideLater() {
        maySheetStart = true
        conflict = nil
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
