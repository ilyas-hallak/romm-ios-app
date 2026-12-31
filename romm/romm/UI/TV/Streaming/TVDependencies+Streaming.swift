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
            log: makeStreamLog()
        ) { room, quality, frameRate, onEvent in
            guard let endpoint = SelkiesEndpoint(room: room) else { return nil }
            let settings = SelkiesStreamSettings(
                width: quality.width, height: quality.height, framesPerSecond: frameRate.rawValue
            )
            return StreamPlayer(
                endpoint: endpoint, settings: settings, playsAudio: true,
                onPicture: { [display] in display.show($0) }, onEvent: onEvent
            )
        }
        return TVStreamView(viewModel: viewModel, display: display, onQuit: onQuit)
    }

    private func makeStreamLog() -> PStreamLog? {
        let file = streamingPreferences.keepsLogs ? StreamFileLog() : nil
        #if REMOTE_LOGS
        return StreamRemoteLog(file: file)
        #else
        return file
        #endif
    }
}
