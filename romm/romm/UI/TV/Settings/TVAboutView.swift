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
        TVSettingsPage(title: "About") {
            TVSettingsSection {
                TVSettingsInfoRow(title: "Version", value: "\(appVersion) (\(buildNumber))")
            }

            TVSettingsSection(header: "Server") {
                TVSettingsInfoRow(title: "Address", value: serverURL ?? "Not set")
                TVSettingsInfoRow(title: "Version", value: serverVersion ?? "Checking…")
            }

            #if REMOTE_LOGS
            TVSettingsSection(footer: "Test builds only. Logs go to the server this build was made with.") {
                RemoteLogStatusReader { status in
                    TVSettingsInfoRow(title: "Log Server", value: status)
                }
            }
            #endif

            TVSettingsSection {
                TVSettingsLinkRow(title: "Licenses") {
                    TVLicensesView()
                }
            }
        }
        .task {
            guard let heartbeat = try? await apiClient.getHeartbeat() else {
                serverVersion = "Unavailable"
                return
            }
            serverVersion = heartbeat.SYSTEM.VERSION
        }
    }
}
