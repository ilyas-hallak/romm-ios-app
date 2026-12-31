#if REMOTE_LOGS
import SwiftUI

/// What the settings show about sending, so a tester can tell whether logs
/// arrive without looking at the server.
nonisolated enum RemoteLogStatus: Sendable, Equatable {
    case notConfigured
    case nothingSentYet
    case paused(waiting: Int)
    case working(lastSuccess: Date)
    case failing(lastSuccess: Date?)
    case credentialsRefused

    var text: String {
        switch self {
        case .notConfigured: "Off, no server in this build"
        case .nothingSentYet: "On, nothing sent yet"
        case .paused(let waiting): "Paused, \(waiting) lines waiting"
        case .working(let lastSuccess): "On, last sent \(Self.time(lastSuccess))"
        case .failing(nil): "Failing, nothing sent yet"
        case .failing(let lastSuccess?): "Failing, last sent \(Self.time(lastSuccess))"
        case .credentialsRefused: "Off, server refused the password"
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }
}

/// Keeps the status text and the switch for sending current while they are on
/// screen. The rows around them differ between iPhone and Apple TV.
struct RemoteLogStatusReader<Content: View>: View {
    @ViewBuilder let content: (String, Binding<Bool>) -> Content
    @State private var status = RemoteLogStatus.notConfigured
    @State private var isSending = true

    var body: some View {
        content(status.text, Binding(get: { isSending }, set: setSending))
            .task {
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }

    private func refresh() async {
        guard let shipper = RemoteLogShipper.shared else { return }
        status = await shipper.status
        isSending = await !shipper.isPaused
    }

    private func setSending(_ sending: Bool) {
        isSending = sending
        Task {
            await RemoteLogShipper.shared?.setPaused(!sending)
            await refresh()
        }
    }
}
#endif
