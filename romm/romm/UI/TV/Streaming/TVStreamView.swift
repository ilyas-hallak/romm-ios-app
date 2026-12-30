import GameController
import SwiftUI

/// Plays one game that runs on the server, full screen.
struct TVStreamView: View {
    @State private var viewModel: TVStreamViewModel
    @State private var display: StreamDisplay
    @FocusState private var focus: TVStreamFocus?
    @Environment(\.scenePhase) private var scenePhase
    private let onQuit: () -> Void

    init(viewModel: TVStreamViewModel, display: StreamDisplay, onQuit: @escaping () -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        _display = State(wrappedValue: display)
        self.onQuit = onQuit
    }

    var body: some View {
        TVGameControllerEventScope(content: content)
            .ignoresSafeArea()
            .onAppear {
                viewModel.onMenuCommand = { handle($0) }
                viewModel.start()
                NotificationCenter.default.post(name: .tvGameTakesPad, object: nil)
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                // It holds this view, which holds the view model.
                viewModel.onMenuCommand = nil
                viewModel.dismissed()
                NotificationCenter.default.post(name: .tvGameReturnsPad, object: nil)
            }
            // On a dialog the Apple TV may sleep, which frees the server.
            .onChange(of: viewModel.screen, initial: true) { _, screen in
                UIApplication.shared.isIdleTimerDisabled = screen == .playing
                if screen == .closed { close() }
            }
            .onChange(of: viewModel.focusItems, initial: true) { _, items in
                // The items are not on screen yet.
                Task {
                    try? await Task.sleep(for: .milliseconds(50))
                    if focus.map(items.contains) != true { focus = items.first }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { viewModel.setInBackground(true) }
                if phase == .active { viewModel.setInBackground(false) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in viewModel.readPad() }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in viewModel.readPad() }
    }

    private var content: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            StreamDisplayView(display: display)
                .ignoresSafeArea()
                // The remote's Menu button only gets here while something has the focus.
                .focusable(viewModel.focusItems.isEmpty)
            if viewModel.screen == .playing {
                if viewModel.showsStatistics { statistics }
                if viewModel.pad == nil { noControllerHint }
            }
            ControlsHintOverlay(
                isGameVisible: viewModel.hasStartedPlaying && viewModel.screen == .playing && viewModel.menu == nil,
                makeHint: viewModel.makeControlsHint
            )
            if let card {
                Color.black.opacity(0.6).ignoresSafeArea()
                card
                    .padding(RommSpacing.cardSpacing)
                    .background(
                        RoundedRectangle(cornerRadius: RommRadii.card).fill(Color.black.opacity(0.75))
                    )
                    .padding(60)
            }
        }
        .animation(.easeOut(duration: 0.2), value: viewModel.menu)
        .onExitCommand { viewModel.exitPressed() }
    }

    private var card: AnyView? {
        switch (viewModel.screen, viewModel.menu) {
        case (.dialog(let dialog), _):
            AnyView(TVStreamDialogView(title: viewModel.title, coverURL: viewModel.coverURL, dialog: dialog, focus: $focus, onChoice: {
                viewModel.activate(.choice($0))
            }))
        case (.playing, .main): AnyView(TVStreamMenuView(viewModel: viewModel, focus: $focus))
        case (.playing, .settings): AnyView(TVStreamSettingsView(viewModel: viewModel, focus: $focus, onCommand: handle))
        case (.playing, nil), (.closed, _): nil
        }
    }

    private var statistics: some View {
        Text(viewModel.statistics.summary)
            .font(.caption2.monospaced())
            .foregroundStyle(.white)
            .padding(16)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: RommRadii.field))
            .padding(60)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
    }

    private var noControllerHint: some View {
        Text("Connect a game controller")
            .font(.title3)
            .foregroundStyle(.white)
            .padding(24)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            .allowsHitTesting(false)
    }

    /// Moves the same focus as the Siri Remote.
    private func handle(_ command: EmulatorMenuCommand) {
        if command == .back { return viewModel.goBack() }
        let items = viewModel.focusItems
        guard let focus, items.contains(focus) else { return focus = items.first }
        if let next = TVStreamFocus.next(after: focus, by: command, in: items) {
            self.focus = next
        } else if case .setting(let setting) = focus, command == .left || command == .right {
            viewModel.step(setting, by: command == .left ? -1 : 1)
        } else if command == .confirm {
            viewModel.activate(focus)
        }
    }

    private func close() {
        Task {
            await GCController.waitUntilPadsAreReleased()
            onQuit()
        }
    }
}

// MARK: - Cards

struct TVStreamDialogView: View {
    let title: String
    let coverURL: URL?
    let dialog: TVStreamDialog
    var focus: FocusState<TVStreamFocus?>.Binding
    let onChoice: (TVStreamDialog.Choice) -> Void

    var body: some View {
        VStack(spacing: RommSpacing.sectionSpacing) {
            VStack(spacing: 18) {
                if dialog.isBusy {
                    TVCoverImage(url: coverURL, cornerRadius: RommRadii.thumbnail)
                        .frame(width: 180, height: 240)
                    ProgressView().padding(.top, 12)
                }
                Text(dialog.title)
                    .font(RommTypography.heading)
                Text(dialog.message ?? (dialog.isBusy ? title : ""))
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            if !dialog.choices.isEmpty {
                VStack(spacing: 18) {
                    ForEach(dialog.choices, id: \.self) { choice in
                        Button(dialog.label(for: choice), role: dialog.isDestructive(choice) ? .destructive : nil) {
                            onChoice(choice)
                        }
                        .buttonStyle(TVPauseMenuButtonStyle(isHighlighted: focus.wrappedValue == .choice(choice)))
                        .focused(focus, equals: .choice(choice))
                    }
                }
                .frame(maxWidth: 640)
            }
        }
        .frame(width: 900)
        .foregroundStyle(.white)
    }
}

private struct TVStreamMenuView: View {
    let viewModel: TVStreamViewModel
    var focus: FocusState<TVStreamFocus?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
            HStack(spacing: 20) {
                TVCoverImage(url: viewModel.coverURL, cornerRadius: RommRadii.thumbnail)
                    .frame(width: 90, height: 120)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Streaming from the Server")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                    Text(viewModel.title)
                        .font(RommTypography.heading)
                        .lineLimit(1)
                    Text("The game keeps running while this menu is open.")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 20) {
                ForEach(viewModel.tiles, id: \.self) { tile in
                    Button { viewModel.activate(.tile(tile)) } label: {
                        VStack(spacing: 12) {
                            Image(systemName: tile.symbolName).font(.system(size: 40))
                            Text(tile.title).font(RommTypography.body)
                        }
                    }
                    .buttonStyle(TVQuickMenuTileStyle(isHighlighted: focus.wrappedValue == .tile(tile), isDestructive: tile == .quit))
                    .focused(focus, equals: .tile(tile))
                }
            }
            .frame(height: 220)
        }
        .frame(width: 1200)
        .foregroundStyle(.white)
    }
}

private struct TVStreamSettingsView: View {
    let viewModel: TVStreamViewModel
    var focus: FocusState<TVStreamFocus?>.Binding
    let onCommand: (EmulatorMenuCommand) -> Void

    var body: some View {
        VStack(spacing: RommSpacing.cardSpacing) {
            Text("Settings")
                .font(RommTypography.heading)
            VStack(spacing: 18) {
                ForEach(viewModel.settings, id: \.self, content: row)
            }
            if viewModel.isQualityForNextStart {
                hint("The new quality applies the next time you start a stream.")
            }
            if viewModel.needsFrameRateMatching {
                hint("For a smooth picture at 50 Hz, turn on Settings \u{2192} Video and Audio \u{2192} Match Content \u{2192} Match Frame Rate on this Apple TV.")
            }
            Button("Close") { viewModel.activate(.closeSettings) }
                .buttonStyle(TVPauseMenuButtonStyle(isHighlighted: focus.wrappedValue == .closeSettings))
                .focused(focus, equals: .closeSettings)
        }
        .frame(width: 1100)
        .foregroundStyle(.white)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(RommTypography.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    private func row(_ setting: TVStreamSetting) -> some View {
        TVMenuValueRow(title: title(of: setting), value: value(of: setting), isFocused: focus.wrappedValue == .setting(setting))
            .focusable()
            .focused(focus, equals: .setting(setting))
            // Takes every direction, so up and down have to be passed on too.
            .onMoveCommand { direction in
                switch direction {
                case .left: onCommand(.left)
                case .right: onCommand(.right)
                case .up: onCommand(.up)
                case .down: onCommand(.down)
                @unknown default: break
                }
            }
            .onTapGesture { viewModel.step(setting, by: 1) }
    }

    private func title(of setting: TVStreamSetting) -> String {
        switch setting {
        case .quality: "Quality"
        case .frameRate: "Frame Rate"
        case .selectButton: "Select Button"
        case .controlsHint: "Show Controls at Start"
        case .statistics: "Show Statistics"
        }
    }

    private func value(of setting: TVStreamSetting) -> String {
        switch setting {
        case .quality: viewModel.quality.title
        case .frameRate: "\(viewModel.frameRate.rawValue) Hz"
        case .selectButton: viewModel.selectButton.title
        case .controlsHint: viewModel.showsControlsHint ? "On" : "Off"
        case .statistics: viewModel.showsStatistics ? "On" : "Off"
        }
    }
}
