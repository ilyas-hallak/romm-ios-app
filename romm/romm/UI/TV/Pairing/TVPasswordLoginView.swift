//
//  TVPasswordLoginView.swift
//  romm-tv
//
//  Username/password fallback for servers that don't support pairing, or for
//  anyone without a second device handy to approve one (App Review included).
//

import SwiftUI

struct TVPasswordLoginView: View {
    @State private var viewModel: TVPasswordLoginViewModel
    @FocusState private var focusedField: Field?
    let onBack: () -> Void

    private enum Field {
        case serverURL, username, password
    }

    init(viewModel: TVPasswordLoginViewModel, onBack: @escaping () -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onBack = onBack
    }

    var body: some View {
        VStack(spacing: 24) {
            Text("Sign in with username and password")
                .font(RommTypography.body)
                .foregroundStyle(.white.opacity(0.7))

            field("https://romm.example.com", text: $viewModel.serverURL, focus: .serverURL)
                .textContentType(.URL)

            field("Username", text: $viewModel.username, focus: .username)
                .textContentType(.username)

            field("Password", text: $viewModel.password, focus: .password, isSecure: true)
                .textContentType(.password)
                .onSubmit { Task { await viewModel.signIn() } }

            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(RommTypography.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(RommColors.coralLight)
                    .frame(maxWidth: 700)
            }

            Button("Sign In") {
                Task { await viewModel.signIn() }
            }
            .buttonStyle(TVCoralButtonStyle())
            .disabled(!viewModel.canSignIn)

            if viewModel.isSigningIn {
                ProgressView()
            }

            Button("Back", role: .cancel) { onBack() }
                .buttonStyle(.bordered)
        }
        .onAppear { focusedField = viewModel.serverURL.isEmpty ? .serverURL : .username }
    }

    private func field(_ prompt: String, text: Binding<String>, focus: Field, isSecure: Bool = false) -> some View {
        Group {
            if isSecure {
                SecureField(prompt, text: text)
            } else {
                TextField(prompt, text: text)
            }
        }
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
                    focusedField == focus ? RommColors.coralLight.opacity(0.6) : Color.white.opacity(0.15),
                    lineWidth: focusedField == focus ? 2 : 1
                )
        )
        .focused($focusedField, equals: focus)
        .disableAutocorrection(true)
    }
}
