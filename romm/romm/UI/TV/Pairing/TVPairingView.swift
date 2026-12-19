//
//  TVPairingView.swift
//  romm-tv
//
//  Enter a server address, then approve this TV from a phone or computer.
//

import SwiftUI

struct TVPairingView: View {
    @State private var viewModel: TVPairingViewModel
    @FocusState private var fieldFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    init(viewModel: TVPairingViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        ZStack {
            background

            VStack(spacing: 48) {
                Text("RomM")
                    .font(RommTypography.title)
                    .foregroundStyle(.white)

                switch viewModel.phase {
                case .enteringServerURL, .starting:
                    serverEntry
                case .waitingForApproval(let userCode, let verificationURL):
                    approvalPending(userCode: userCode, verificationURL: verificationURL)
                case .failed(let message):
                    failure(message: message)
                case .paired:
                    EmptyView()
                case .classicLogin:
                    TVPasswordLoginView(
                        viewModel: viewModel.passwordLoginViewModel,
                        onBack: { viewModel.dismissOtherOptions() }
                    )
                }
            }
            .padding(80)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            fieldFocused = true
            viewModel.checkSharedSignIn()
        }
        .onChange(of: scenePhase) { _, newPhase in
            // iCloud sync from the iPhone can lag, so re-check
            // whenever this screen becomes visible again.
            if newPhase == .active {
                viewModel.checkSharedSignIn()
            }
        }
    }

    /// Dark purple gradient with two soft glows, the same visual language as
    /// the iPhone setup screen's `SetupBackground`, rebuilt from the shared
    /// `RommColors` tokens (`SetupTheme` itself isn't in the tvOS target).
    private var background: some View {
        ZStack {
            RommColors.backgroundGradient

            Circle()
                .fill(RommColors.setupBlob)
                .frame(width: 460, height: 560)
                .offset(x: -170, y: -240)
                .opacity(0.4)
                .blur(radius: 50)

            Ellipse()
                .fill(RommColors.coralGradient)
                .frame(width: 380, height: 420)
                .offset(x: 190, y: 380)
                .opacity(0.4)
                .blur(radius: 50)
        }
        .ignoresSafeArea()
    }

    private var serverEntry: some View {
        VStack(spacing: 24) {
            Text("Enter your RomM server address")
                .font(RommTypography.body)
                .foregroundStyle(.white.opacity(0.7))

            TextField("https://romm.example.com", text: $viewModel.serverURL)
                .textFieldStyle(.plain)
                .font(RommTypography.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 700)
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .background(
                    RoundedRectangle(cornerRadius: RommRadii.field)
                        .fill(Color.white.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: RommRadii.field)
                        .strokeBorder(
                            fieldFocused ? RommColors.coralLight.opacity(0.6) : Color.white.opacity(0.15),
                            lineWidth: fieldFocused ? 2 : 1
                        )
                )
                .focused($fieldFocused)
                .disableAutocorrection(true)
                .onSubmit { Task { await viewModel.startPairing() } }

            Button("Pair This Apple TV") {
                Task { await viewModel.startPairing() }
            }
            .buttonStyle(TVCoralButtonStyle())
            .disabled(!viewModel.canStartPairing)

            if case .starting = viewModel.phase {
                ProgressView()
            }

            Button("Other sign-in options") {
                viewModel.showOtherOptions()
            }
            .buttonStyle(.plain)
            .font(RommTypography.body)
            .foregroundStyle(.white.opacity(0.7))
            .disabled(viewModel.isBusy)
        }
    }

    private func approvalPending(userCode: String, verificationURL: String) -> some View {
        HStack(spacing: 64) {
            VStack(alignment: .leading, spacing: 24) {
                if viewModel.isSharedServerURL {
                    Text("Server from your iPhone")
                        .font(RommTypography.body)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Text("On your phone or computer, go to")
                    .font(RommTypography.body)
                    .foregroundStyle(.white.opacity(0.7))
                Text(verificationURL)
                    .font(RommTypography.headline)
                    .foregroundStyle(.white)
                Text("and enter this code")
                    .font(RommTypography.body)
                    .foregroundStyle(.white.opacity(0.7))
                Text(userCode)
                    .font(.system(size: 56, weight: .bold, design: .monospaced))
                    .tracking(8)
                    .foregroundStyle(RommColors.coralLight)

                Button(viewModel.isSharedServerURL ? "Use Another Server" : "Cancel", role: .cancel) {
                    viewModel.cancelPairing()
                }
                .buttonStyle(.bordered)
            }

            QRCodeView(content: verificationURL)
                .frame(width: 280, height: 280)
                .padding(24)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: RommRadii.card))
        }
    }

    private func failure(message: String) -> some View {
        VStack(spacing: 24) {
            Text(message)
                .font(RommTypography.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.7))
            Button("Try Again") { viewModel.retry() }
                .buttonStyle(TVCoralButtonStyle())
            Button("Other sign-in options") {
                viewModel.showOtherOptions()
            }
            .buttonStyle(.plain)
            .font(RommTypography.body)
            .foregroundStyle(.white.opacity(0.7))
        }
    }
}

/// Coral-gradient primary button, the tvOS counterpart of the iPhone setup
/// screen's filled button. Lifts and glows on focus, like a tvOS card.
struct TVCoralButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(RommTypography.headline)
            .foregroundStyle(RommColors.onCoral)
            .padding(.horizontal, 56)
            .padding(.vertical, 22)
            .background(RommColors.coralGradient)
            .clipShape(RoundedRectangle(cornerRadius: RommRadii.field))
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .shadow(color: RommColors.coralDark.opacity(isFocused ? 0.5 : 0), radius: 16, y: 8)
            .animation(.easeOut(duration: 0.2), value: isFocused)
    }
}
