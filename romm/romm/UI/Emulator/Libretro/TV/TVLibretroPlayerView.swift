import GameController
import SwiftUI
import UIKit

/// Entry point for #260's "Play" hook: hand it a resolved ROM file and the
/// core its platform maps to (`PlatformSlugToLibretroCore.map`), and it runs
/// the libretro session full-screen with no touch overlay.
///
/// `cloudSync` is optional and defaults to `nil`: battery saves and states
/// still work locally without it (see `TVLibretroPlayerViewModel`), and the
/// caller wires in a real `CloudSaveSyncService` once its own networking/auth
/// layer exists.
struct TVLibretroPlayerView: View {
    @State private var viewModel: TVLibretroPlayerViewModel
    @State private var showMenu = false
    @State private var isQuitting = false
    @State private var hasController = Self.anyExtendedGamepadConnected()

    private let onQuit: () -> Void
    private let getLastSyncUseCase: PGetLastSyncUseCase?
    private let sharesStatesWithIPhone: Bool
    private let faceButtonPreference: PGamepadFaceButtonPreference?

    init(
        romFileURL: URL,
        romId: Int,
        core: LibretroCore,
        resumeSlot: Int? = nil,
        cloudSync: CloudSaveSyncService? = nil,
        getLastSyncUseCase: PGetLastSyncUseCase? = nil,
        sharesStatesWithIPhone: Bool = false,
        faceButtonPreference: PGamepadFaceButtonPreference? = nil,
        onQuit: @escaping () -> Void
    ) {
        self._viewModel = State(wrappedValue: TVLibretroPlayerViewModel(
            romFileURL: romFileURL,
            romId: romId,
            core: core,
            resumeSlot: resumeSlot,
            cloudSync: cloudSync,
            faceButtonPreference: faceButtonPreference
        ))
        self.getLastSyncUseCase = getLastSyncUseCase
        self.onQuit = onQuit
        self.sharesStatesWithIPhone = sharesStatesWithIPhone
        self.faceButtonPreference = faceButtonPreference
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let session = viewModel.session, !viewModel.isLoading {
                TVLibretroHostView(viewController: session.viewController)
                    .ignoresSafeArea()
            }
            if viewModel.isLoading {
                ProgressView()
                    .foregroundStyle(.white)
            }
            if let error = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Text("Libretro Error").font(.headline).foregroundStyle(.white)
                    Text(error).font(.caption).foregroundStyle(.white.opacity(0.7))
                    Button("Close", action: onQuit)
                }
                .padding()
            }
            if !hasController, !viewModel.isLoading, viewModel.errorMessage == nil {
                Text("Connect a game controller")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .padding(24)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .animation(.easeOut(duration: 0.25), value: viewModel.isLoading)
        .onAppear {
            viewModel.onMenuRequested = { showMenu = true }
            viewModel.bootstrap()
        }
        .onDisappear {
            viewModel.teardown()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            hasController = Self.anyExtendedGamepadConnected()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            hasController = Self.anyExtendedGamepadConnected()
        }
        .onChange(of: showMenu) { _, presented in
            // Skip resume when the user is quitting: the session is about to
            // be torn down, kicking the core run-loop back to life would race
            // with that.
            if presented {
                viewModel.session?.pause()
                viewModel.session?.beginMenuNavigation()
            } else if !isQuitting {
                viewModel.session?.endMenuNavigation()
                viewModel.session?.resume()
            }
        }
        .fullScreenCover(isPresented: $showMenu) {
            TVPauseMenuView(
                session: viewModel.session,
                romId: viewModel.romId,
                getLastSyncUseCase: getLastSyncUseCase,
                sharesStatesWithIPhone: sharesStatesWithIPhone,
                faceButtonPreference: faceButtonPreference,
                onResume: { showMenu = false },
                onQuit: {
                    isQuitting = true
                    showMenu = false
                    onQuit()
                }
            )
        }
    }

    /// The Siri Remote also shows up as a `GCController`, but only with a
    /// micro gamepad profile; it cannot drive gameplay (see
    /// `LibretroSession.attachConnectedControllers`), so it does not count
    /// here either.
    private static func anyExtendedGamepadConnected() -> Bool {
        GCController.controllers().contains { $0.extendedGamepad != nil }
    }
}

private struct TVLibretroHostView: UIViewControllerRepresentable {
    let viewController: UIViewController
    func makeUIViewController(context: Context) -> UIViewController { viewController }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
