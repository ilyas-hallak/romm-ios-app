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
            RemoteLogStatusReader { status, isSending in
                TVSettingsSection(
                    footer: "Test builds only. While sending is off, logs are kept and sent later, until the app is closed."
                ) {
                    TVSettingsInfoRow(title: "Log Server", value: status)
                    TVSettingsToggleRow(title: "Send Logs", isOn: isSending)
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
