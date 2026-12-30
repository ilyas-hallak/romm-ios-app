import SwiftUI

extension TVDependencies {
    func makeStreamView(game: TVStreamGame, onQuit: @escaping () -> Void) -> TVStreamView {
        let display = StreamDisplay()
        let viewModel = TVStreamViewModel(
            game: game,
            coordinator: streamingCoordinators.current,
            preferences: streamingPreferences,
            selectButtonPreference: selectButtonPreference,
            controlsHintPreference: controlsHintPreference,
            pad: TVStreamPad(
                profilePreference: controllerProfilePreference, selectButtonPreference: selectButtonPreference
            ),
            display: SystemDisplayCriteriaMatcher(),
            audioSession: SystemStreamAudioSession(),
            backgroundTime: SystemBackgroundTime(),
            log: streamingPreferences.keepsLogs ? StreamFileLog() : nil
        ) { room, quality, frameRate, onEvent in
            guard let endpoint = SelkiesEndpoint(room: room) else { return nil }
            var settings = SelkiesStreamSettings()
            settings.width = quality.width
            settings.height = quality.height
            settings.framesPerSecond = frameRate.rawValue
            return StreamPlayer(
                endpoint: endpoint, settings: settings, playsAudio: true,
                onPicture: { [display] in display.show($0) }, onEvent: onEvent
            )
        }
        return TVStreamView(viewModel: viewModel, display: display, onQuit: onQuit)
    }
}
