import SwiftUI
import Testing
import UIKit
@testable import romm

@MainActor
struct AppViewTests {

    /// SwiftUI builds the root view again whenever something the app reads
    /// changes, a download is enough. The screens must keep their `AppData`,
    /// it holds the selected tab.
    @Test func keepsItsAppDataWhenTheRootViewIsBuiltAgain() async throws {
        let first = makeViewModel()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIHostingController(rootView: AppView(appViewModel: first))
        window.rootViewController = host
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(300))

        host.rootView = AppView(appViewModel: makeViewModel())
        try await Task.sleep(for: .milliseconds(300))
        first.appData.updateError("Still connected")

        let deadline = ContinuousClock.now + .seconds(5)
        while host.presentedViewController == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(host.presentedViewController is UIAlertController)
        window.isHidden = true
    }

    private func makeViewModel() -> AppViewModel {
        let viewModel = AppViewModel(
            factory: MockDependencyFactory(setupRepository: SignedInSetup(url: "https://home.example")),
            notificationCenter: NotificationCenter()
        )
        viewModel.appState = .authenticationFailed
        return viewModel
    }
}
