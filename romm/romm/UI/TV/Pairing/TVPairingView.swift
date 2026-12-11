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

    init(viewModel: TVPairingViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 48) {
            Text("RomM")
                .font(.system(size: 64, weight: .bold))

            switch viewModel.phase {
            case .enteringServerURL, .starting:
                serverEntry
            case .waitingForApproval(let userCode, let verificationURL):
                approvalPending(userCode: userCode, verificationURL: verificationURL)
            case .failed(let message):
                failure(message: message)
            case .paired:
                EmptyView()
            }
        }
        .padding(80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .onAppear { fieldFocused = true }
    }

    private var serverEntry: some View {
        VStack(spacing: 24) {
            Text("Enter your RomM server address")
                .font(.title3)
                .foregroundStyle(.secondary)

            TextField("https://romm.example.com", text: $viewModel.serverURL)
                .textFieldStyle(.plain)
                .font(.title2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 700)
                .focused($fieldFocused)
                .disableAutocorrection(true)
                .onSubmit { Task { await viewModel.startPairing() } }

            Button("Pair This Apple TV") {
                Task { await viewModel.startPairing() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.canStartPairing)

            if case .starting = viewModel.phase {
                ProgressView()
            }
        }
    }

    private func approvalPending(userCode: String, verificationURL: String) -> some View {
        HStack(spacing: 64) {
            VStack(alignment: .leading, spacing: 24) {
                Text("On your phone or computer, go to")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text(verificationURL)
                    .font(.title2)
                    .bold()
                Text("and enter this code")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text(userCode)
                    .font(.system(size: 56, weight: .bold, design: .monospaced))
                    .tracking(8)

                Button("Cancel", role: .cancel) { viewModel.cancelPairing() }
                    .buttonStyle(.bordered)
            }

            QRCodeView(content: verificationURL)
                .frame(width: 280, height: 280)
                .padding(24)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private func failure(message: String) -> some View {
        VStack(spacing: 24) {
            Text(message)
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Try Again") { viewModel.retry() }
                .buttonStyle(.borderedProminent)
        }
    }
}
