import SwiftUI

/// Uploads that must not go to the signed in account as they are.
struct HeldBackRomUploadsSection: View {
    private let queueManager = RomUploadQueueManager.shared
    @Binding var jobToUpload: RomUploadJob?
    @State private var isConfirmingDelete = false

    var body: some View {
        if !queueManager.unassignedJobs.isEmpty {
            Section {
                ForEach(queueManager.unassignedJobs) { job in
                    row(for: job)
                }
            } header: {
                Text("Not Assigned")
            } footer: {
                Text("These were added before the app kept uploads apart per account, or while it was not certain who is signed in. Nothing is sent until you choose Upload.")
            }
        }
        if !queueManager.otherAccountsJobs.isEmpty {
            Section {
                LabeledContent("Waiting", value: queueManager.otherAccountsJobs.count, format: .number)
                Button("Delete", role: .destructive) { isConfirmingDelete = true }
                    .alert("Delete Uploads of Other Accounts?", isPresented: $isConfirmingDelete) {
                        Button("Delete", role: .destructive) { queueManager.discard(queueManager.otherAccountsJobs) }
                        Button("Cancel", role: .cancel) { }
                    } message: {
                        Text("They have not been uploaded yet. The copies in this app are deleted.")
                    }
            } header: {
                Text("Other Accounts")
            } footer: {
                Text("They are only sent when their own account is signed in.")
            }
        }
    }

    private func row(for job: RomUploadJob) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(job.fileName)
                Text(job.platformName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Upload…") { jobToUpload = job }
                .buttonStyle(.borderless)
        }
        .swipeActions {
            Button("Delete", role: .destructive) { queueManager.discard([job]) }
        }
    }
}
