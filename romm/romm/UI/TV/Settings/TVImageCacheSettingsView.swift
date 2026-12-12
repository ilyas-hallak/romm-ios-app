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
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
                    Text("Disk Cache")
                        .font(RommTypography.headline)

                    Text("\(cacheStatistics.formattedDiskUsage) · \(cacheStatistics.diskPercentage)% used")
                        .font(RommTypography.body)
                        .foregroundStyle(.secondary)
                }

                Button(role: .destructive) {
                    showingClearConfirmation = true
                } label: {
                    Label("Clear Cache", systemImage: "trash")
                        .font(RommTypography.body)
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
        .navigationTitle("Image Cache")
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
