//
//  TVImageCacheSettingsView.swift
//  romm-tv
//

import SwiftUI
import Kingfisher

struct TVImageCacheSettingsView: View {
    @State private var cacheStatistics = ImageCacheSettings.shared.getCacheStatistics()
    @State private var showingClearConfirmation = false

    var body: some View {
        List {
            Section {
                TVSettingsRowLabel(title: "Disk Cache", value: cacheStatistics.formattedDiskUsage)
            } footer: {
                Text("\(cacheStatistics.diskPercentage)% used")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button(role: .destructive) {
                    showingClearConfirmation = true
                } label: {
                    TVSettingsRowLabel(title: "Clear Cache", isDestructive: true)
                }
            }
        }
        .background(RommColors.background)
        .onAppear { refreshStatistics() }
        .confirmationDialog(
            "Clear all cached images?",
            isPresented: $showingClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                KingfisherCacheManager.shared.clearAllCaches()
                refreshStatistics()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func refreshStatistics() {
        KingfisherCacheManager.shared.getCacheUsageAsync { _, diskUsed in
            cacheStatistics = CacheStatistics(
                memoryCacheUsedMB: 0,
                memoryCacheLimitMB: 100,
                diskCacheUsedMB: diskUsed / (1024 * 1024),
                diskCacheLimitMB: ImageCacheSettings.shared.diskCacheLimitMB,
                memoryUtilization: 0,
                diskUtilization: Double(diskUsed) / Double(ImageCacheSettings.shared.diskCacheLimitBytes)
            )
        }
    }
}
