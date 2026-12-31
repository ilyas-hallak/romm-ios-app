import SwiftUI

/// Games whose saves are held back from sync until it is known whose they are.
struct UnassignedGamesView: View {
    @State private var viewModel: UnassignedGamesViewModel

    init() {
        _viewModel = State(initialValue: UnassignedGamesViewModel())
    }

    var body: some View {
        List {
            Section {
                ForEach(viewModel.games) { game in
                    row(for: game)
                }
                if viewModel.games.isEmpty {
                    Text("Every game is assigned.")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("These games were saved before the app kept servers and accounts apart, "
                    + "and it is not certain that they belong to this one. "
                    + "They stay on this device and stay playable, their saves are not synced.")
            }
        }
        .navigationTitle("Not Assigned")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "Assign to This Server?",
            isPresented: Binding(
                get: { viewModel.confirmation != nil },
                set: { if !$0 { viewModel.confirmation = nil } }
            ),
            presenting: viewModel.confirmation
        ) { confirmation in
            Button("Assign") { viewModel.assign(confirmation) }
            Button("Cancel", role: .cancel) { }
        } message: { confirmation in
            Text(message(for: confirmation))
        }
        .alert(
            "Not Assigned",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private func row(for game: UnassignedGame) -> some View {
        HStack {
            Text(viewModel.displayName(of: game))
            Spacer()
            if viewModel.checkingGameId == game.id {
                ProgressView()
            } else {
                Button("Assign") {
                    Task { await viewModel.prepareAssignment(of: game) }
                }
                .buttonStyle(.borderless)
                .disabled(viewModel.checkingGameId != nil)
            }
        }
    }

    private func message(for confirmation: UnassignedGamesViewModel.Confirmation) -> String {
        let file = confirmation.serverFileName.map { " (\($0))" } ?? ""
        return String(localized: "On this server the saves will belong to \(confirmation.serverGameName)\(file). Only continue if that is the same game as \(viewModel.displayName(of: confirmation.game)).")
    }
}
