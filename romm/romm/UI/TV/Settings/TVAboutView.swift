//
//  TVAboutView.swift
//  romm-tv
//

import SwiftUI

struct TVAboutView: View {
    let serverURL: String?
    let apiClient: PRommAPIClient
    @State private var serverVersion: String?

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.settingsSectionSpacing) {
                VStack(alignment: .leading, spacing: RommSpacing.settingsGroupSpacing) {
                    Text("App")
                        .font(RommTypography.headline)
                    Text("Version \(appVersion) (\(buildNumber))")
                        .font(RommTypography.body)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: RommSpacing.settingsGroupSpacing) {
                    Text("Server")
                        .font(RommTypography.headline)
                    Text(serverURL ?? "Not set")
                        .font(RommTypography.body)
                        .foregroundStyle(.secondary)
                    Text(serverVersion ?? "Checking version…")
                        .font(RommTypography.body)
                        .foregroundStyle(.secondary)
                }

                NavigationLink {
                    TVLicensesView()
                } label: {
                    TVSettingsRowLabel(title: "Licenses")
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
        .task {
            guard let heartbeat = try? await apiClient.getHeartbeat() else {
                serverVersion = "Version unavailable"
                return
            }
            serverVersion = "Version \(heartbeat.SYSTEM.VERSION)"
        }
    }
}
