import SwiftUI

/// Status over one ROM's sync, scoped down from the sync overview rather than
/// its own manual file manager: the same negotiate-and-run logic, the same
/// plan, just for this one game.
struct SyncSaveSheet: View {
    @State var viewModel: SyncSaveViewModel
    let onDismiss: () -> Void
    var factory: PDependencyFactory = DefaultDependencyFactory.shared

    @State private var conflictViewModel: BatteryConflictViewModel?
    @State private var backupToRestore: BatteryBackup?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                switch viewModel.state {
                case .idle, .loading:
                    loadingSection
                case .failed(let error):
                    failureSection(error)
                case .loaded:
                    statusSection
                    syncSection
                }
                if !viewModel.backups.isEmpty { backupsSection }
                advancedSection
            }
            .confirmationDialog(
                "Restore This Backup?",
                isPresented: Binding(get: { backupToRestore != nil }, set: { if !$0 { backupToRestore = nil } }),
                titleVisibility: .visible,
                presenting: backupToRestore
            ) { backup in
                Button("Restore") { Task { await viewModel.restore(backup) } }
                Button("Cancel", role: .cancel) { }
            } message: { _ in
                Text("The current battery save is backed up first. The save on the server stays as it is.")
            }
            .navigationTitle(viewModel.rom.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Error", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button("OK") { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .sheet(item: $viewModel.exportItem, onDismiss: { viewModel.cleanupExportTemp() }) { item in
                ShareSheet(activityItems: [item.url])
            }
            .sheet(item: $conflictViewModel) { conflictViewModel in
                BatteryConflictResolutionSheet(viewModel: conflictViewModel, romName: viewModel.rom.name)
            }
        }
        .task {
            if case .idle = viewModel.state {
                await viewModel.load()
            }
        }
    }

    // MARK: - Status

    private var statusSection: some View {
        Section {
            batteryRow
            statesRow
        } header: {
            Text("Status")
        } footer: {
            if let meta = viewModel.lastSyncMeta {
                Text("Last synced \(meta.date.relativeAbbreviated()), "
                    + (meta.trigger == .automatic ? "automatic" : "manual"))
            }
        }
    }

    @ViewBuilder
    private var batteryRow: some View {
        switch viewModel.batteryStatus {
        case .inSync:
            statusRow(icon: "equal.circle.fill", tint: .secondary, title: "Battery Save", detail: Text("In sync"))
        case .willUpload:
            statusRow(icon: "arrow.up.circle.fill", tint: .blue, title: "Battery Save", detail: Text("Will upload"))
        case .willDownload:
            statusRow(icon: "arrow.down.circle.fill", tint: .green, title: "Battery Save", detail: Text("Will download"))
        case .conflict:
            VStack(alignment: .leading, spacing: 8) {
                statusRow(
                    icon: "exclamationmark.triangle.fill", tint: .orange, title: "Battery Save", detail: Text("Conflict"),
                    explanation: "\(viewModel.conflictReason ?? "Changed on this device and on the server since the last sync.") Not synced for now."
                )
                Button("Resolve…") {
                    conflictViewModel = factory.makeBatteryConflictViewModel(
                        romId: viewModel.rom.id, saveId: viewModel.conflictSaveId
                    ) { await viewModel.load() }
                }
                .font(.callout)
            }
        case .noSaveYet:
            statusRow(icon: "icloud.slash", tint: .secondary, title: "Battery Save", detail: Text("No save yet"))
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var statesRow: some View {
        switch viewModel.statesStatus {
        case .inSync:
            statusRow(icon: "equal.circle.fill", tint: .secondary, title: "Save States", detail: Text("In sync"))
        case .pending(let count):
            statusRow(
                icon: "arrow.up.arrow.down.circle.fill", tint: .blue, title: "Save States",
                detail: Text(statesPendingDetail(count: count))
            )
        case .unavailable:
            statusRow(icon: "exclamationmark.triangle.fill", tint: .orange, title: "Save States", detail: Text("Could not check"))
        }
    }

    private func statesPendingDetail(count: Int) -> String {
        count == 1 ? String(localized: "1 state will sync") : String(localized: "\(count) states will sync")
    }

    private func statusRow(
        icon: String, tint: Color, title: LocalizedStringKey, detail: Text, explanation: LocalizedStringKey? = nil
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let explanation {
                    Text(explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            detail
                .font(.callout)
                .foregroundStyle(tint == .secondary ? .secondary : tint)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Sync

    private var syncSection: some View {
        Section {
            Button {
                Task { await viewModel.syncThisGame() }
            } label: {
                HStack {
                    Spacer()
                    if viewModel.isSyncing {
                        ProgressView().padding(.trailing, 8)
                    }
                    Text("Sync This Game")
                        .fontWeight(.semibold)
                    Spacer()
                }
            }
            .disabled(!viewModel.canSync)
        } footer: {
            if let summary = viewModel.lastSyncSummary {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary)
                    ForEach(viewModel.lastSyncErrors, id: \.self) { error in
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Backups

    private var backupsSection: some View {
        Section {
            ForEach(viewModel.backups) { backup in
                Button { backupToRestore = backup } label: { backupRow(backup) }
                    .foregroundStyle(.primary)
            }
        } header: {
            Text("Backups")
        } footer: {
            Text("Battery saves that were replaced on this device. Tap one to restore it.")
        }
    }

    private func backupRow(_ backup: BatteryBackup) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: backup.origin == .server ? "cloud" : "iphone")
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(backup.date, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                Text(backup.origin == .server ? "From the server" : "From this device")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(backup.sizeBytes.formatted(.byteCount(style: .file)))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Advanced

    private var advancedSection: some View {
        Section {
            Button {
                viewModel.exportLocalBattery()
            } label: {
                Label("Export Local Battery Save", systemImage: "square.and.arrow.up")
            }
            Button {
                Task { await viewModel.exportServerBattery() }
            } label: {
                HStack {
                    Label("Export Server Battery Save", systemImage: "square.and.arrow.up")
                    if viewModel.isExportingServerSave {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.isExportingServerSave)
        } header: {
            Text("Advanced")
        } footer: {
            Text("Saves a copy of the battery save as a .srm file you can share or move elsewhere.")
        }
    }

    // MARK: - Loading / failure

    private var loadingSection: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                Text("Asking the server what would change…")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func failureSection(_ error: SyncPreviewError) -> some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(error.localizedDescription)
            }
        } header: {
            Text("Not Available")
        }
    }
}
