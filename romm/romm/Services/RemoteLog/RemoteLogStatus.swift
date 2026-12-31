#if REMOTE_LOGS
import SwiftUI

/// What the settings show about sending, so a tester can tell whether logs
/// arrive without looking at the server.
nonisolated enum RemoteLogStatus: Sendable, Equatable {
    case notConfigured
    case nothingSentYet
    case working(lastSuccess: Date)
    case failing(lastSuccess: Date?)
    case credentialsRefused

    var text: String {
        switch self {
        case .notConfigured: "Off, no server in this build"
        case .nothingSentYet: "On, nothing sent yet"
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

/// Keeps the status text current while it is on screen. The row around it
/// differs between iPhone and Apple TV.
struct RemoteLogStatusReader<Content: View>: View {
    @ViewBuilder let content: (String) -> Content
    @State private var status = RemoteLogStatus.notConfigured

    var body: some View {
        content(status.text)
            .task {
                while !Task.isCancelled {
                    status = await RemoteLogShipper.shared?.status ?? .notConfigured
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }
}
#endif
