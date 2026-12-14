//
//  TVRedownloadOverlay.swift
//  romm-tv
//
//  The one place every entry point that can redownload a purged game shows
//  that it is doing so: Continue Playing, the Home hero, the Top Shelf deep
//  link, the Detail screen and the Downloads tab all present this over
//  their own content instead of each drawing their own progress UI.
//

import SwiftUI

struct TVRedownloadOverlay: View {
    let romName: String
    let status: DownloadTask.Status?
    let failureMessage: String?
    let onCancel: () -> Void
    let onDismissFailure: () -> Void

    @FocusState private var isButtonFocused: Bool

    private var isActive: Bool { failureMessage == nil }

    var body: some View {
        ZStack {
            Color.black.opacity(0.75)
                .ignoresSafeArea()

            VStack(spacing: 24) {
                if let failureMessage {
                    failureContent(failureMessage)
                } else {
                    progressContent
                }
            }
            .frame(maxWidth: 640)
            .padding(56)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous))
        }
        .onAppear { isButtonFocused = true }
        // The Siri Remote's Menu button, same as pressing the button on screen.
        .onExitCommand {
            if isActive { onCancel() } else { onDismissFailure() }
        }
    }

    private var progressContent: some View {
        VStack(spacing: 20) {
            ProgressView()
                .controlSize(.large)

            Text("Downloading \(romName) again")
                .font(RommTypography.headline)
                .multilineTextAlignment(.center)

            if case .downloading(let progress, let bytesPerSecond) = status {
                if let progress {
                    ProgressView(value: progress)
                        .frame(maxWidth: 400)
                }
                Text(DownloadTask.progressLabel(progress: progress, bytesPerSecond: bytesPerSecond))
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            } else if case .finalizing = status {
                Text("Finishing up…")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            Button("Cancel", role: .cancel, action: onCancel)
                .buttonStyle(.bordered)
                .focused($isButtonFocused)
        }
    }

    private func failureContent(_ message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("Can't Play \(romName)")
                .font(RommTypography.headline)
                .multilineTextAlignment(.center)

            Text(message)
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("OK", action: onDismissFailure)
                .buttonStyle(.borderedProminent)
                .tint(RommColors.accent)
                .focused($isButtonFocused)
        }
    }
}

extension View {
    /// Covers this screen with `TVRedownloadOverlay` while `isPresented` is
    /// true. The only wiring a screen does itself: every value the overlay
    /// shows comes from the coordinator through the entry point's own view
    /// model or controller, so there is nothing left to duplicate here.
    func redownloadOverlay(
        isPresented: Bool,
        romName: String,
        status: DownloadTask.Status?,
        failureMessage: String?,
        onCancel: @escaping () -> Void,
        onDismissFailure: @escaping () -> Void
    ) -> some View {
        overlay {
            if isPresented {
                TVRedownloadOverlay(
                    romName: romName,
                    status: status,
                    failureMessage: failureMessage,
                    onCancel: onCancel,
                    onDismissFailure: onDismissFailure
                )
            }
        }
    }
}
