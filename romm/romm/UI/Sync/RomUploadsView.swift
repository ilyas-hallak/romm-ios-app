//
//  RomUploadsView.swift
//  romm
//
//  Where "Uploads" in the account menu leads, the one place the upload
//  queue is shown.
//

import SwiftUI

struct RomUploadsView: View {
    private let queueManager = RomUploadQueueManager.shared
    @State private var jobToUpload: RomUploadJob?

    var body: some View {
        List {
            RomUploadsSection()
            HeldBackRomUploadsSection(jobToUpload: $jobToUpload)
        }
        .overlay {
            if queueManager.jobs.isEmpty, queueManager.unassignedJobs.isEmpty, queueManager.otherAccountsJobs.isEmpty {
                ContentUnavailableView(
                    String(localized: "No Uploads"),
                    systemImage: "arrow.up.circle"
                )
            }
        }
        .sheet(item: $jobToUpload) { job in
            RomUploadSheet(viewModel: RomUploadSheetViewModel(
                file: queueManager.stagedFile(for: job), waitingJob: job
            ))
        }
        .navigationTitle(String(localized: "Uploads"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        RomUploadsView()
    }
}
