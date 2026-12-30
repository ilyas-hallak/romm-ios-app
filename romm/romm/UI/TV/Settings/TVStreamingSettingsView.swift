import SwiftUI

struct TVStreamingSettingsView: View {
    @Bindable private var offer: TVStreamingOffer
    private let preferences: PStreamingPreferences
    @State private var quality: StreamQuality
    @State private var showsStatistics: Bool
    @State private var keepsLogs: Bool

    init(offer: TVStreamingOffer, preferences: PStreamingPreferences) {
        self.offer = offer
        self.preferences = preferences
        _quality = State(initialValue: preferences.quality)
        _showsStatistics = State(initialValue: preferences.showsStatistics)
        _keepsLogs = State(initialValue: preferences.keepsLogs)
    }

    var body: some View {
        TVSettingsPage(title: "Streaming") {
            TVSettingsSection(
                footer: "The game runs on your RomM server and this Apple TV shows the picture. "
                    + "Meant for your home network, a cable works best."
            ) {
                TVSettingsToggleRow(title: "Stream Games from the Server", isOn: $offer.isEnabled)
            }

            if offer.isEnabled {
                TVSettingsSection(footer: "A higher quality needs a faster network and server.") {
                    TVSettingsPickerRow(
                        title: "Quality", options: StreamQuality.allCases, selection: $quality, optionTitle: \.title
                    )
                    .onChange(of: quality) { _, newValue in preferences.quality = newValue }
                }

                TVSettingsSection(
                    header: "Troubleshooting",
                    footer: "The log holds numbers about the connection, nothing about your games or your server."
                ) {
                    TVSettingsToggleRow(title: "Show Statistics", isOn: $showsStatistics)
                        .onChange(of: showsStatistics) { _, newValue in preferences.showsStatistics = newValue }
                    TVSettingsToggleRow(title: "Keep a Log", isOn: $keepsLogs)
                        .onChange(of: keepsLogs) { _, newValue in preferences.keepsLogs = newValue }
                }
            }
        }
        // The menu of a stream changes these too.
        .onAppear {
            quality = preferences.quality
            showsStatistics = preferences.showsStatistics
        }
    }
}
